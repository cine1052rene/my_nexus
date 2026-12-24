import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/link_item.dart';
import '../../../shared/data/data_paths.dart';

/// 한 사용자의 DB허브 항목(링크·메모·캡처) 저장소 — **폰 우선 + 바뀐 것만 동기화**.
///
/// 예전(1.0.0)에는 화면을 열 때마다, 분류 탭을 바꿀 때마다 서버에 "전체 목록"을
/// 다시 물어봐서 링크 728개면 매번 728건을 읽었다 (느리고 읽기 비용이 쌓임).
///
/// 지금:
///  1. 시작하면 폰에 남아 있는 목록(Firestore 기기 캐시)을 바로 보여준다 — 서버 읽기 0
///  2. 서버에는 "마지막으로 받은 것 이후 바뀐 문서"(updatedAt ≥ 기준점)만 구독한다
///  3. 하루 한 번(또는 당겨서 새로고침) 전체를 다시 받아 맞춘다 — 다른 기기에서
///     지운 항목, 구버전 앱이 updatedAt 없이 쓴 항목을 놓치지 않기 위한 안전망
///     그 사이에도 앱을 켤 때 서버와 개수가 다르면 바로 전체를 다시 받는다
///  4. 저장·수정·삭제는 폰 목록에 즉시 반영하고 서버에도 바로 쓴다(백업 = 유실 없음)
///
/// 분류(유튜브·인스타…) 필터는 서버가 아니라 이 목록에서 한다 — 탭 전환 비용 0.
class LinkRepository {
  final String uid;
  final CollectionReference<Map<String, dynamic>> _col;

  LinkRepository(
    this.uid, {
    FirebaseFirestore? db,
    @visibleForTesting this.serverGet,
    this.retryDelay = const Duration(seconds: 10),
  }) : _col = UserPaths(uid, db: db).links;

  /// 테스트에서 서버 접속 실패를 흉내 낼 때만 쓴다
  final Future<QuerySnapshot<Map<String, dynamic>>> Function()? serverGet;

  /// 전체 받기에 실패했을 때 첫 재시도까지 (이후 2배씩, 최대 5분)
  final Duration retryDelay;

  /// 전체 다시 받기 주기
  static const fullSyncInterval = Duration(hours: 24);

  final Map<String, LinkItem> _items = {};
  final _changes = StreamController<List<LinkItem>>.broadcast();
  StreamSubscription<QuerySnapshot<Map<String, dynamic>>>? _deltaSub;
  Future<void>? _starting;
  List<LinkItem> _sorted = const [];

  /// 마지막으로 서버와 맞춘 시각 (화면 표시용)
  DateTime? lastSyncedAt;

  /// 마지막 전체 받기가 실패했는가 (오프라인 등). 목록이 비어 있을 때 화면이
  /// '저장된 링크가 없어요'와 '연결하지 못했어요'를 구별하는 데 쓴다.
  bool syncFailed = false;

  bool _disposed = false;
  Timer? _retryTimer;
  int _retries = 0;
  bool _retrying = false;

  /// 최신순 현재 목록 (복사본 아님 — 수정하지 말 것)
  List<LinkItem> get items => _sorted;

  /// 현재 목록을 먼저 주고, 이후 바뀔 때마다 새 목록을 준다
  Stream<List<LinkItem>> watch() async* {
    await ensureStarted();
    yield _sorted;
    yield* _changes.stream;
  }

  Future<void> ensureStarted() => _starting ??= _start();

  Future<void> _start() async {
    // ① 폰에 있는 목록 먼저 (서버 읽기 없음)
    try {
      final cached = await _col.get(const GetOptions(source: Source.cache));
      _replaceAll(cached.docs);
    } catch (_) {}

    // ② 비었거나 하루가 지났으면 전체를 받는다
    final prefs = await SharedPreferences.getInstance();
    final lastFull = prefs.getInt(_fullSyncKey);
    final stale =
        lastFull == null ||
        DateTime.now().difference(
              DateTime.fromMillisecondsSinceEpoch(lastFull),
            ) >
            fullSyncInterval;
    final needFull = _items.isEmpty || stale;
    if (needFull) {
      await _fullSync(prefs);
    } else {
      _emit();
    }

    // ③ 이후로는 바뀐 것만
    _listenDelta();

    // ④ 폰 목록을 그대로 믿은 경우, 서버와 개수가 맞는지 뒤에서 확인
    if (!needFull) unawaited(verifyCount());
  }

  /// 폰 목록과 서버의 개수가 다르면 전체를 다시 받는다. 다시 받았으면 true.
  ///
  /// 폰 캐시가 일부만 남아 있어도 비어 있지만 않으면 하루 동안 그대로 보여줘서
  /// 옛 링크가 사라진 것처럼 보일 수 있었다 (12-24 점검). 개수 집계는 1,000건당
  /// 읽기 1회라 전체를 매번 받는 것보다 훨씬 싸다.
  /// 방금 저장한 항목·아직 안 온 변경분 때문에 잠깐 어긋날 수 있어 [settle] 뒤 재확인한다.
  Future<bool> verifyCount({Duration settle = const Duration(seconds: 4)}) async {
    try {
      if (await _countMatches()) return false;
      await Future<void>.delayed(settle);
      if (_disposed || await _countMatches() || _disposed) return false;
      debugPrint('LinkRepository: 개수 불일치 → 전체 재동기화');
      await _fullSync();
      if (!_disposed) _listenDelta();
      return !syncFailed;
    } catch (e) {
      debugPrint('LinkRepository count check failed: $e'); // 오프라인 등
      return false;
    }
  }

  Future<bool> _countMatches() async {
    final server = (await _col.count().get()).count;
    return server == null || server == _items.length;
  }

  String get _fullSyncKey => 'links_full_sync_$uid';

  Future<int> _fullSync([SharedPreferences? prefs]) async {
    try {
      final snap = await (serverGet?.call() ??
          _col.get(const GetOptions(source: Source.server)));
      syncFailed = false;
      _retries = 0;
      _retryTimer?.cancel();
      _replaceAll(snap.docs);
      lastSyncedAt = DateTime.now();
      (prefs ?? await SharedPreferences.getInstance()).setInt(
        _fullSyncKey,
        lastSyncedAt!.millisecondsSinceEpoch,
      );
    } catch (e) {
      // 오프라인이면 폰 목록으로 계속. 변경분 구독은 '최근 바뀐 것'만 받으므로
      // 옛 링크를 못 채운다 — 성공할 때까지 전체 받기를 다시 시도한다
      debugPrint('LinkRepository full sync failed: $e');
      syncFailed = true;
      _scheduleRetry();
    }
    _emit();
    return _items.length;
  }

  void _scheduleRetry() {
    if (_disposed) return;
    final wait = retryDelay * (1 << _retries.clamp(0, 5));
    _retries++;
    _retryTimer?.cancel();
    _retryTimer = Timer(
      wait > const Duration(minutes: 5) ? const Duration(minutes: 5) : wait,
      _retryNow,
    );
  }

  Future<void> _retryNow() async {
    if (_retrying || _disposed) return;
    _retrying = true;
    _retryTimer?.cancel();
    try {
      await _fullSync();
    } finally {
      _retrying = false;
    }
    if (!_disposed && !syncFailed) _listenDelta();
  }

  /// 기준점 = 가지고 있는 항목 중 가장 늦은 수정 시각(서버 시각).
  /// 같은 시각 문서를 놓치지 않으려고 '이상(≥)'으로 받는다 — 겹쳐도 덮어쓸 뿐이다.
  void _listenDelta() {
    _deltaSub?.cancel();
    DateTime? point;
    for (final i in _items.values) {
      final u = i.updatedAt;
      if (u != null && (point == null || u.isAfter(point))) point = u;
    }
    point ??= DateTime.now().subtract(const Duration(hours: 1));
    _deltaSub = _col
        .where('updatedAt', isGreaterThanOrEqualTo: Timestamp.fromDate(point))
        // 연결 상태가 바뀐 것도 받는다 — 서버가 다시 응답하면 재시도 시간을
        // 기다리지 않고 바로 전체를 받기 위해
        .snapshots(includeMetadataChanges: true)
        .listen((snap) {
          if (syncFailed && !snap.metadata.isFromCache) unawaited(_retryNow());
          var changed = false;
          for (final c in snap.docChanges) {
            final data = c.doc.data();
            if (c.type == DocumentChangeType.removed || data == null) {
              // 이 기준점 이후 문서가 서버에서 지워짐 (다른 기기 삭제)
              if (!c.doc.metadata.hasPendingWrites) {
                changed |= _items.remove(c.doc.id) != null;
              }
              continue;
            }
            _items[c.doc.id] = LinkItem.fromMap(c.doc.id, data);
            changed = true;
          }
          if (changed) _emit();
        }, onError: (e) => debugPrint('LinkRepository delta error: $e'));
  }

  void _replaceAll(List<QueryDocumentSnapshot<Map<String, dynamic>>> docs) {
    _items
      ..clear()
      ..addEntries(
        docs.map((d) => MapEntry(d.id, LinkItem.fromMap(d.id, d.data()))),
      );
  }

  void _emit() {
    _sorted = _items.values.toList()
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    if (!_changes.isClosed) _changes.add(_sorted);
  }

  // ── 동기화 (당겨서 새로고침) ─────────────────────────────
  /// 전체를 다시 받아 맞춘다. 받은 항목 수를 돌려준다.
  Future<int> refresh() async {
    await ensureStarted();
    final n = await _fullSync();
    _listenDelta();
    return n;
  }

  // ── 조회 (폰 목록에서, 비용 0) ────────────────────────────
  /// 같은 콘텐츠가 이미 있는지 — 폰 목록에서 먼저 찾고, 목록이 비어 있을 때만 서버에 묻는다
  Future<LinkItem?> findDuplicate({
    required String urlKey,
    required String url,
  }) async {
    await ensureStarted();
    for (final i in _items.values) {
      if (i.urlKey == urlKey || (url.isNotEmpty && i.url == url)) return i;
    }
    if (_items.isNotEmpty) return null;
    final byKey = await _col.where('urlKey', isEqualTo: urlKey).limit(1).get();
    if (byKey.docs.isNotEmpty) return LinkItem.fromFirestore(byKey.docs.first);
    return null;
  }

  // ── 쓰기 (폰 목록 즉시 반영 + 서버 저장) ──────────────────
  /// 수정 시각은 서버 시각으로 — 기기마다 시계가 달라도 변경분 동기화가 어긋나지 않게
  static FieldValue _serverNow() => FieldValue.serverTimestamp();

  Future<void> add(LinkItem item) async {
    _items[item.id] = item;
    _emit();
    final data = item.toFirestore()..['updatedAt'] = _serverNow();
    await _col.doc(item.id).set(data);
  }

  /// 전체 덮어쓰기 (편집 화면 저장)
  Future<void> replace(LinkItem item) async {
    _items[item.id] = item;
    _emit();
    final data = item.toFirestore()..['updatedAt'] = _serverNow();
    await _col.doc(item.id).update(data);
  }

  /// 일부 필드만 갱신 — 다른 기기에서 동시에 고친 필드를 지우지 않는다
  Future<void> update(String id, Map<String, Object?> fields) async {
    final cur = _items[id];
    if (cur != null) {
      final merged = cur.toFirestore()
        ..addAll(fields)
        ..['updatedAt'] = DateTime.now();
      _items[id] = LinkItem.fromMap(id, merged);
      _emit();
    }
    await _col.doc(id).update({...fields, 'updatedAt': _serverNow()});
  }

  /// 여러 항목에 같은 필드를 한 번에 — 화면 갱신 1번, 서버는 묶음 쓰기(500개씩)
  Future<void> updateMany(Iterable<String> ids, Map<String, Object?> fields) async {
    final list = ids.toList();
    for (final id in list) {
      final cur = _items[id];
      if (cur == null) continue;
      final merged = cur.toFirestore()
        ..addAll(fields)
        ..['updatedAt'] = DateTime.now();
      _items[id] = LinkItem.fromMap(id, merged);
    }
    _emit();
    for (var i = 0; i < list.length; i += 500) {
      final batch = _col.firestore.batch();
      for (final id in list.skip(i).take(500)) {
        batch.update(_col.doc(id), {...fields, 'updatedAt': _serverNow()});
      }
      await batch.commit();
    }
  }

  /// 지우기 전 잠깐 숨김 (되돌리기용) — 서버는 그대로.
  /// 앱이 그 사이 꺼지면 다음 동기화 때 다시 나타난다 (지워지는 쪽보다 안전)
  void hideLocally(Iterable<String> ids) {
    for (final id in ids) {
      _items.remove(id);
    }
    _emit();
  }

  /// 숨긴 항목 되살리기 (되돌리기)
  void restoreLocally(Iterable<LinkItem> items) {
    for (final i in items) {
      _items[i.id] = i;
    }
    _emit();
  }

  Future<void> delete(String id) async {
    _items.remove(id);
    _emit();
    await _col.doc(id).delete();
  }

  void dispose() {
    _disposed = true;
    _retryTimer?.cancel();
    _deltaSub?.cancel();
    _changes.close();
  }
}

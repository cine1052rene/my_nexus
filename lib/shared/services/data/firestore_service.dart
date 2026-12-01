import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:firebase_auth/firebase_auth.dart';
import '../../data/data_paths.dart';
import '../../../features/calendar/models/schedule_event.dart';
import '../../../features/myroom/models/video_clip.dart';
import '../../../features/myroom/models/myroom_tag.dart';

/// 로그인하지 않은 상태에서 사용자 데이터에 접근하려 할 때 발생.
class NotSignedInException implements Exception {
  @override
  String toString() => '로그인이 필요합니다.';
}

/// Firestore CRUD 서비스 + 사용량 추적
///
/// **데이터는 전부 `users/{uid}/` 하위에 격리된다.** 예전에는 links·events·
/// video_clips·settings가 최상위 전역 컬렉션이라 로그인한 모든 사용자가
/// 서로의 데이터를 읽고 쓸 수 있었다(싱글 유저 전제). 다중 사용자 배포에는
/// 치명적이므로 서브컬렉션 구조로 전환했다.
///
/// 서브컬렉션을 쓰면 보안 규칙이 경로만으로 완결되고, 쿼리에서 소유자
/// 필터를 빠뜨려 데이터가 새는 실수 자체가 불가능해진다.
class FirestoreService {
  static final FirestoreService _instance = FirestoreService._();
  factory FirestoreService() => _instance;
  FirestoreService._();


  // 사용량 카운터 (세션 기반)
  int _reads = 0;
  int _writes = 0;
  int _deletes = 0;

  int get reads => _reads;
  int get writes => _writes;
  int get deletes => _deletes;

  /// 현재 로그인 사용자 uid (미로그인 시 null)
  String? get currentUid => FirebaseAuth.instance.currentUser?.uid;

  // ── 경로는 data_paths.dart 한 곳에서만 정한다 ──────────────
  UserPaths get _paths {
    final uid = currentUid;
    if (uid == null) throw NotSignedInException();
    return UserPaths(uid);
  }

  CollectionReference<Map<String, dynamic>> get _eventsCol => _paths.events;
  CollectionReference<Map<String, dynamic>> get _clipsCol => _paths.clips;
  DocumentReference<Map<String, dynamic>> get _myroomTagsDoc =>
      _paths.setting('myroom_tags');

  // 링크(DB허브)는 features/hub/data/link_repository.dart 가 맡는다
  // (폰 우선 + 바뀐 것만 동기화, 2026-12-01 분리)

  // ── 일정/이벤트 CRUD ────────────────────────────────────────
  Stream<List<ScheduleEvent>> eventsStream() {
    if (currentUid == null) return Stream.value(const []);
    return _eventsCol.snapshots().map((snap) {
      _reads += snap.docs.length;
      return snap.docs.map((d) => ScheduleEvent.fromFirestore(d)).toList();
    });
  }

  Future<void> addEvent(ScheduleEvent event) async {
    await _eventsCol.doc(event.id).set(event.toFirestore());
    _writes++;
  }

  Future<void> updateEvent(ScheduleEvent event) async {
    await _eventsCol.doc(event.id).update(event.toFirestore());
    _writes++;
  }

  Future<void> deleteEvent(String id) async {
    await _eventsCol.doc(id).delete();
    _deletes++;
  }

  // ── 마이룸 비디오 클립 CRUD ─────────────────────────────────
  Stream<List<VideoClip>> clipsStream({String? platform}) {
    if (currentUid == null) return Stream.value(const []);
    Query<Map<String, dynamic>> q =
        _clipsCol.orderBy('createdAt', descending: true);
    if (platform != null && platform != 'all') {
      q = q.where('platform', isEqualTo: platform);
    }
    return q.snapshots().map((snap) {
      _reads += snap.docs.length;
      return snap.docs.map((d) => VideoClip.fromFirestore(d)).toList();
    });
  }

  Future<void> addClip(VideoClip clip) async {
    await _clipsCol.doc(clip.id).set(clip.toFirestore());
    _writes++;
  }

  Future<void> updateClip(VideoClip clip) async {
    await _clipsCol.doc(clip.id).update(clip.toFirestore());
    _writes++;
  }

  Future<void> deleteClip(String id) async {
    await _clipsCol.doc(id).delete();
    _deletes++;
  }

  // ── 마이룸 태그 설정 ────────────────────────────────────────
  Stream<List<MyroomTag>> myroomTagsStream() {
    if (currentUid == null) return Stream.value(MyroomTag.defaults);
    return _myroomTagsDoc.snapshots().map((snap) {
      if (!snap.exists || snap.data() == null) return MyroomTag.defaults;
      final raw = snap.data()!['tags'] as List<dynamic>?;
      if (raw == null || raw.isEmpty) return MyroomTag.defaults;
      return raw
          .map((e) => MyroomTag.fromMap(e as Map<String, dynamic>))
          .toList();
    });
  }

  Future<void> saveMyroomTags(List<MyroomTag> tags) async {
    await _myroomTagsDoc.set({'tags': tags.map((t) => t.toMap()).toList()});
    _writes++;
  }

  // ── 사용량 리셋 ─────────────────────────────────────────────
  void resetCounters() {
    _reads = 0;
    _writes = 0;
    _deletes = 0;
  }
}

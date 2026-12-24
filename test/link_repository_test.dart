import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:fake_cloud_firestore/fake_cloud_firestore.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/features/hub/data/link_repository.dart';
import 'package:my_nexus/features/hub/models/link_item.dart';
import 'package:shared_preferences/shared_preferences.dart';

LinkItem _item(String id, {String category = 'youtube', int day = 1, String? key}) =>
    LinkItem(
      id: id,
      url: 'https://example.com/$id',
      title: '제목 $id',
      category: category,
      createdAt: DateTime(2026, 11, day),
      urlKey: key ?? 'k:$id',
      status: LinkStatus.unseen,
    );

void main() {
  late FakeFirebaseFirestore db;
  setUp(() {
    SharedPreferences.setMockInitialValues({});
    db = FakeFirebaseFirestore();
  });

  test('서버에 있던 항목을 처음 시작할 때 받아온다 (최신순)', () async {
    final col = db.collection('users').doc('u1').collection('links');
    await col.doc('a').set(_item('a', day: 1).toFirestore());
    await col.doc('b').set(_item('b', day: 3).toFirestore());
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    expect(repo.items.map((i) => i.id), ['b', 'a']);
    repo.dispose();
  });

  test('저장·부분 갱신·삭제가 폰 목록에 즉시 반영되고 서버에도 쓰인다', () async {
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    await repo.add(_item('x'));
    expect(repo.items.single.id, 'x');

    await repo.update('x', {'intent': 'try', 'keep': true});
    expect(repo.items.single.intent, 'check'); // 옛 값은 새 분류로 읽힌다
    expect(repo.items.single.keep, isTrue);
    final doc = await db.doc('users/u1/links/x').get();
    expect(doc['intent'], 'try');
    expect(doc['updatedAt'], isA<Timestamp>()); // 서버 시각으로 기록

    await repo.delete('x');
    expect(repo.items, isEmpty);
    expect((await db.doc('users/u1/links/x').get()).exists, isFalse);
    repo.dispose();
  });

  test('여러 개 한 번에 분류 (묶음 쓰기)', () async {
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    await repo.add(_item('m1'));
    await repo.add(_item('m2'));
    await repo.updateMany(['m1', 'm2'], {'intent': 'cook'});
    expect(repo.items.every((l) => l.intent == 'cook'), isTrue);
    expect((await db.doc('users/u1/links/m2').get())['intent'], 'cook');
    repo.dispose();
  });

  test('지우기 전 숨김·되돌리기는 서버를 건드리지 않는다', () async {
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    final x = _item('h');
    await repo.add(x);
    repo.hideLocally(['h']);
    expect(repo.items, isEmpty);
    expect((await db.doc('users/u1/links/h').get()).exists, isTrue);
    repo.restoreLocally([x]);
    expect(repo.items.single.id, 'h');
    repo.dispose();
  });

  test('폰 목록이 일부만 남으면 개수 비교로 전체를 다시 받는다', () async {
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    await repo.add(_item('a'));
    await repo.add(_item('b'));
    expect(await repo.verifyCount(settle: Duration.zero), isFalse); // 같으면 그대로
    repo.hideLocally(['a']); // 폰에서만 빠진 상태
    expect(await repo.verifyCount(settle: Duration.zero), isTrue);
    expect(repo.items.length, 2);
    repo.dispose();
  });

  test('서버 접속에 실패하면 실패로 표시하고, 연결되면 스스로 불러온다', () async {
    final col = db.collection('users').doc('u1').collection('links');
    await col.doc('a').set(_item('a').toFirestore());
    var online = false;
    final repo = LinkRepository('u1', db: db,
        retryDelay: const Duration(milliseconds: 20),
        serverGet: () async => online ? col.get() : throw StateError('offline'));
    await repo.ensureStarted();
    expect(repo.syncFailed, isTrue);
    repo.hideLocally(['a']); // 폰에는 아무것도 없는 상태
    online = true;
    await Future<void>.delayed(const Duration(milliseconds: 150));
    expect(repo.syncFailed, isFalse);
    expect(repo.items.single.id, 'a');
    repo.dispose();
  });

  test('중복 확인은 폰 목록에서 (키 또는 주소)', () async {
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    await repo.add(_item('x', key: 'yt:abc'));
    expect((await repo.findDuplicate(urlKey: 'yt:abc', url: 'zz'))?.id, 'x');
    expect((await repo.findDuplicate(urlKey: 'none', url: 'https://example.com/x'))?.id, 'x');
    expect(await repo.findDuplicate(urlKey: 'none', url: 'other'), isNull);
    repo.dispose();
  });

  test('사용자별로 분리 — 다른 사용자 항목은 보이지 않는다', () async {
    await db.collection('users').doc('u2').collection('links').doc('o')
        .set(_item('o').toFirestore());
    final repo = LinkRepository('u1', db: db);
    await repo.ensureStarted();
    expect(repo.items, isEmpty);
    repo.dispose();
  });

  test('watch는 현재 목록을 먼저, 이후 변경을 준다', () async {
    final repo = LinkRepository('u1', db: db);
    final seen = <int>[];
    final sub = repo.watch().listen((l) => seen.add(l.length));
    await repo.ensureStarted();
    await Future<void>.delayed(Duration.zero);
    await repo.add(_item('x'));
    await Future<void>.delayed(Duration.zero);
    expect(seen.first, 0);
    expect(seen.last, 1);
    await sub.cancel();
    repo.dispose();
  });
}

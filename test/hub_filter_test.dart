import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/core/constants/app_constants.dart';
import 'package:my_nexus/features/hub/models/link_item.dart';
import 'package:my_nexus/features/hub/providers/hub_provider.dart';
import 'package:my_nexus/features/hub/widgets/unseen_filter_banner.dart';

LinkItem _l(String id, String? status) => LinkItem(
    id: id, url: 'https://e.com/$id', title: id, category: 'youtube',
    createdAt: DateTime(2026), status: status);

void main() {
  test('분류 아이콘 — 개수 많은 순, 기타는 맨 뒤, 메모·캡처 없음', () {
    final ids = HubCategory.filterOrder(
        {'etc': 78, 'youtube': 615, 'facebook': 52, 'instagram': 58, 'memo': 99})
        .map((c) => c.id).toList();
    expect(ids.take(4), ['all', 'youtube', 'instagram', 'facebook']);
    expect(ids.last, 'etc');
    expect(ids, contains('github'));
    expect(ids, isNot(contains('memo')));
    expect(ids, isNot(contains('capture')));
  });

  test("'기타'로 저장된 깃허브 링크는 깃허브로 읽힌다", () {
    String cat(String url, String c) =>
        LinkItem.fromMap('x', {'url': url, 'category': c}).category;
    expect(cat('https://github.com/a/b', 'etc'), 'github');
    expect(cat('https://example.com', 'etc'), 'etc');
    expect(cat('https://github.com/a/b', 'naver'), 'naver'); // 직접 고른 분류 유지
  });

  testWidgets('안 본 것만 띠 — 개수 표시, 전체 보기로 끄면 사라진다', (t) async {
    await t.pumpWidget(ProviderScope(
      overrides: [
        allLinksProvider.overrideWith((ref) => Stream.value(
            [_l('a', LinkStatus.unseen), _l('b', null), _l('c', LinkStatus.seen)])),
        hubUnseenOnlyProvider.overrideWith((ref) => true),
      ],
      child: const MaterialApp(home: Scaffold(body: UnseenFilterBanner())),
    ));
    await t.pumpAndSettle();
    expect(find.text('안 본 것만 보는 중 · 1개 / 전체 3개'), findsOneWidget);
    await t.tap(find.text('전체 보기'));
    await t.pumpAndSettle();
    expect(find.textContaining('안 본 것만'), findsNothing);
  });
}

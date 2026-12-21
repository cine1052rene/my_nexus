import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/features/chat/services/chat_query.dart';
import 'package:my_nexus/features/chat/services/chat_query_executor.dart';
import 'package:my_nexus/features/chat/services/chat_query_parser.dart';
import 'package:my_nexus/features/chat/widgets/chat_suggestions.dart';
import 'package:my_nexus/features/hub/models/link_item.dart';
import 'package:my_nexus/features/hub/screens/sort_screen.dart';
import 'package:my_nexus/features/hub/services/intent_suggester.dart';

LinkItem _l(String id,
        {String? intent, bool keep = false, String? status, String title = '제목'}) =>
    LinkItem(
        id: id,
        url: 'https://ex.com/$id',
        title: title,
        category: 'youtube',
        createdAt: DateTime(2026, 12, 10),
        intent: intent,
        keep: keep,
        status: status);

void main() {
  final all = [
    _l('a', intent: LinkIntent.cook),
    _l('b', intent: LinkIntent.buy, keep: true),
    _l('c', status: LinkStatus.unseen),
    _l('d', intent: LinkIntent.buy),
  ];

  test('옛 분류는 새 분류로 읽힌다', () {
    expect(LinkIntent.normalize('ref'), LinkIntent.check);
    expect(LinkIntent.normalize('try'), LinkIntent.check);
    expect(LinkIntent.normalize('buy'), LinkIntent.buy);
    expect(LinkIntent.normalize('xyz'), isNull);
    final m = LinkItem.fromMap('x', {'url': 'u', 'intent': 'ref', 'keep': true});
    expect(m.intent, LinkIntent.check);
    expect(m.keep, isTrue);
  });

  test('분류·보관·안 봄 질문은 기기에서 처리', () {
    final cook = ChatQueryParser.parse('요리로 저장한 링크 보여줘');
    expect(cook.intent, LinkIntent.cook);
    expect(cook.isLocal, isTrue);
    expect(cook.keywords, isEmpty);
    expect(ChatQueryExecutor.run(cook, all).links.map((l) => l.id), ['a']);

    final buy = ChatQueryParser.parse('살 것으로 저장한 링크 몇 개야?');
    expect(buy.action, QueryAction.count);
    expect(ChatQueryExecutor.run(buy, all).text, contains('2개'));

    final keep = ChatQueryParser.parse('오래 보관 표시한 링크 보여줘');
    expect(keep.keepOnly, isTrue);
    expect(ChatQueryExecutor.run(keep, all).links.map((l) => l.id), ['b']);

    final unseen = ChatQueryParser.parse('아직 안 본 링크 보여줘');
    expect(unseen.unseenOnly, isTrue);
    expect(ChatQueryExecutor.run(unseen, all).links.map((l) => l.id), ['c']);
  });

  test('"요리 관련 링크"는 분류가 아니라 지금처럼 주제 검색', () {
    final q = ChatQueryParser.parse('요리 관련 링크 찾아줘');
    expect(q.intent, isNull);
  });

  test('추천 질문은 AI 1개 빼고 전부 기기 처리', () {
    final s = buildChatSuggestions(DateTime(2026, 12, 21));
    final ai = s.where((x) => !ChatQueryParser.parse(x.text).isLocal).toList();
    expect(ai.length, 1);
    expect(ai.single.text, contains('정리해줘'));
  });

  test('분류 안 된 링크 → 기기 처리 + 정리 화면 범위', () {
    final q = ChatQueryParser.parse('분류 안 된 링크 보여줘');
    expect(q.unclassifiedOnly, isTrue);
    expect(q.isLocal, isTrue);
    expect(q.sortScope, SortScope.unclassified);
    expect(ChatQueryExecutor.run(q, all).links.map((l) => l.id), ['c']);
    expect(ChatQueryParser.parse('요리로 저장한 링크 보여줘').sortScope, LinkIntent.cook);
    expect(ChatQueryParser.parse('오래 보관 표시한 링크 보여줘').sortScope, SortScope.keep);
  });

  test('정리 화면 범위 판정', () {
    expect(SortScope.matches(all[2], SortScope.unclassified), isTrue);
    expect(SortScope.matches(all[0], SortScope.unclassified), isFalse);
    expect(SortScope.matches(all[1], SortScope.keep), isTrue);
    expect(SortScope.matches(all[1], LinkIntent.buy), isTrue);
  });

  test('제목으로 분류 추천 — 확실할 때만', () {
    expect(IntentSuggester.suggest(_l('x', title: '백종원 김치찌개 황금 레시피')), LinkIntent.cook);
    expect(IntentSuggester.suggest(_l('x', title: '쿠팡 최저가 핫딜 모음')), LinkIntent.buy);
    expect(IntentSuggester.suggest(_l('x', title: '파이썬 코딩 강의 1강')), LinkIntent.study);
    expect(IntentSuggester.suggest(_l('x', title: '오늘의 브이로그')), isNull);
  });
}

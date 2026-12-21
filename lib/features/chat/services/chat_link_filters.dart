/// 분류·보관·안 봄으로 찾는 질문 해석 (1.2.0) — 파서 500줄 제한으로 분리.
///
/// "요리로 저장한 링크", "살 것 보여줘", "📌 보관한 링크", "아직 안 본 링크"는
/// 전부 기기 안에서 처리한다 (AI 토큰 0).
library;

import '../../hub/models/link_item.dart';

class LinkFilterMatch {
  final String? intent;
  final bool unclassifiedOnly;
  final bool keepOnly;
  final bool unseenOnly;

  /// 찾은 표현을 지운 나머지 문장 — 키워드로 다시 잡히지 않게
  final String rest;
  const LinkFilterMatch(
      {this.intent,
      this.unclassifiedOnly = false,
      this.keepOnly = false,
      this.unseenOnly = false,
      required this.rest});

  bool get any => intent != null || unclassifiedOnly || keepOnly || unseenOnly;
}

class ChatLinkFilters {
  ChatLinkFilters._();

  static const _mark = r'\s*(?:으로|로)?\s*(?:저장|표시|분류|고른|체크)한?';

  /// 분류 이름 뒤에 '로 저장한·표시한·분류' 가 붙어야 분류로 본다.
  /// ("요리 관련 링크"는 지금처럼 주제 검색으로 남긴다)
  static final Map<String, RegExp> _intentPatterns = {
    LinkIntent.cook: RegExp('(?:요리|레시피)$_mark'),
    LinkIntent.check: RegExp('(?:내용\\s*확인|확인할\\s*것|나중에\\s*볼\\s*것)(?:$_mark)?'),
    LinkIntent.study: RegExp('공부$_mark'),
    LinkIntent.summary: RegExp('(?:단순\\s*요약|요약할\\s*것)(?:$_mark)?'),
    LinkIntent.buy: RegExp('(?:살\\s*것|살\\s*거|쇼핑)(?:$_mark)?'),
  };

  static final _keep = RegExp(
      r'(?:📌|오래\s*보관|장기\s*보관|보관\s*(?:표시|중)|지우지\s*말(?:\s*것)?)'
      r'(?:\s*(?:으로|로)?\s*(?:표시|체크|저장|해\s*둔|해둔)한?)?');
  static final _unclassified =
      RegExp(r'분류\s*(?:안\s*(?:된|한)|없는|안된|안한)|미분류|분류되지\s*않은');
  static final _unseen = RegExp(r'(?:아직\s*)?안\s*본|못\s*본|안\s*읽은');

  static LinkFilterMatch detect(String text) {
    var rest = text;
    var unclassifiedOnly = false;
    final uc = _unclassified.firstMatch(rest);
    if (uc != null) {
      unclassifiedOnly = true;
      rest = rest.replaceRange(uc.start, uc.end, ' ');
    }
    String? intent;
    for (final e in _intentPatterns.entries) {
      final m = e.value.firstMatch(rest);
      if (m != null) {
        intent = e.key;
        rest = rest.replaceRange(m.start, m.end, ' ');
        break;
      }
    }
    var keepOnly = false;
    final k = _keep.firstMatch(rest);
    if (k != null) {
      keepOnly = true;
      rest = rest.replaceRange(k.start, k.end, ' ');
    }
    var unseenOnly = false;
    final u = _unseen.firstMatch(rest);
    if (u != null) {
      unseenOnly = true;
      rest = rest.replaceRange(u.start, u.end, ' ');
    }
    return LinkFilterMatch(
        intent: intent,
        unclassifiedOnly: unclassifiedOnly,
        keepOnly: keepOnly,
        unseenOnly: unseenOnly,
        rest: rest);
  }

  static bool matches(LinkItem l,
      {String? intent,
      bool unclassifiedOnly = false,
      bool keepOnly = false,
      bool unseenOnly = false}) {
    if (intent != null && l.intent != intent) return false;
    if (unclassifiedOnly && l.intent != null) return false;
    if (keepOnly && !l.keep) return false;
    // 안 봄 = 새로 저장 후 아직 안 연 것 (1.1.0 이전 항목은 기록이 없어 제외)
    if (unseenOnly && l.status != LinkStatus.unseen) return false;
    return true;
  }

  /// 답변 문구용 — "🍳 요리 · 📌 보관 · 안 본"
  static List<String> labels(
      {String? intent,
      bool unclassifiedOnly = false,
      bool keepOnly = false,
      bool unseenOnly = false}) => [
        if (unseenOnly) '안 본',
        if (unclassifiedOnly) '분류 안 된',
        if (intent != null) LinkIntent.labels[intent]!,
        if (keepOnly) '📌 보관',
      ];
}

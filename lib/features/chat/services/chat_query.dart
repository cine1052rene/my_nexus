/// 챗봇 질문을 로컬에서 처리하기 위한 의도(intent) 모델.
///
/// 사용자의 DB허브 관련 질문 대부분은 "목록/개수/필터/최근"처럼
/// 단순 조회라 LLM이 필요 없다. 이 모델은 자연어 질문을
/// 로컬 Dart 쿼리로 변환하기 위한 중간 표현이다.
library;

import '../../hub/models/link_item.dart';
import 'chat_date_range.dart';

export 'chat_date_range.dart' show DateRange;

/// 질문이 요구하는 동작 유형
enum QueryAction {
  /// 조건에 맞는 링크 나열 — "유튜브 링크 보여줘"
  list,

  /// 개수만 응답 — "인스타 링크 몇 개야?"
  count,

  /// 최신순 나열 — "최근 저장한 거 뭐야?"
  recent,

  /// 키워드/주제 관련도 순 나열 — "요리 관련 링크 찾아줘"
  search,

  /// 요약·설명 요청 — 로컬로 링크를 추린 뒤 그 일부만 LLM에 전달
  summarize,

  /// 관심 분포 — 기간 내 주제·출처·키워드 집계 (기기 처리)
  interests,

  /// 로컬 처리 불가 → 일반 LLM 대화로 폴백
  unknown,
}

/// 파싱된 질문
class ChatQuery {
  final QueryAction action;

  /// HubCategory.id (youtube/instagram/...) — null이면 전체
  final String? categoryId;

  /// YoutubeKeyword.id (yt_cooking/yt_tech/...) — null이면 주제 무관
  final String? topicId;

  /// 위 두 가지로 안 잡힌 자유 검색어
  final List<String> keywords;

  /// 사용자가 "5개만" 처럼 개수를 지정한 경우
  final int? limit;

  /// 저장일 기간 — "지난주", "11월 3일부터 10일까지"
  final DateRange? range;

  /// 플랫폼을 **출처가 아니라 주제**로 말한 경우의 플랫폼 id.
  /// "유튜브 관련 링크 정리해줘" → 유튜브에서 저장한 링크가 아니라
  /// 유튜브 운영·제작에 관한 링크. ("유튜브에서 저장한"이면 [categoryId])
  final String? subjectId;

  /// 저장 분류 ([LinkIntent]) — "요리로 저장한 링크"
  final String? intent;

  /// 분류를 아직 안 고른 것만
  final bool unclassifiedOnly;

  /// 📌 오래 보관 표시한 것만
  final bool keepOnly;

  /// 아직 안 본 것만
  final bool unseenOnly;

  const ChatQuery({
    required this.action,
    this.categoryId,
    this.topicId,
    this.keywords = const [],
    this.limit,
    this.range,
    this.subjectId,
    this.intent,
    this.unclassifiedOnly = false,
    this.keepOnly = false,
    this.unseenOnly = false,
  });

  static const unknown = ChatQuery(action: QueryAction.unknown);

  /// 네트워크 호출 없이 기기에서 완결 가능한가
  bool get isLocal =>
      action != QueryAction.unknown && action != QueryAction.summarize;

  /// LLM이 필요하지만, 전체가 아닌 추려진 링크만 넘기면 되는가
  bool get needsLlm => action == QueryAction.summarize;

  /// 결과를 정리 화면에서 이어서 볼 때의 범위 키 (SortScope와 같은 값)
  String get sortScope => unclassifiedOnly
      ? 'none'
      : intent ?? (keepOnly ? 'keep' : (unseenOnly ? 'unseen' : 'all'));

  /// 카테고리·주제·키워드 중 하나라도 조건이 걸려 있는가
  bool get hasFilter =>
      categoryId != null ||
      topicId != null ||
      keywords.isNotEmpty ||
      range != null ||
      subjectId != null ||
      intent != null ||
      unclassifiedOnly ||
      keepOnly ||
      unseenOnly;

  @override
  String toString() =>
      'ChatQuery(action: $action, category: $categoryId, topic: $topicId, '
      'subject: $subjectId, keywords: $keywords, limit: $limit, range: $range, '
      'intent: $intent, keep: $keepOnly, unseen: $unseenOnly)';
}

/// 로컬 쿼리 실행 결과
class ChatQueryResult {
  /// 말풍선에 표시할 텍스트
  final String text;

  /// 텍스트 아래에 카드로 렌더링할 링크들
  final List<LinkItem> links;

  /// 조건에 맞는 전체 개수 (links는 limit으로 잘린 일부일 수 있음)
  final int totalMatched;

  const ChatQueryResult({
    required this.text,
    this.links = const [],
    this.totalMatched = 0,
  });

  bool get isEmpty => links.isEmpty;
}

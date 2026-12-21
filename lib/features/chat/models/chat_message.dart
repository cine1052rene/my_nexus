import '../../hub/models/link_item.dart';

enum MessageRole { user, bot }

class ChatMessage {
  final String text;
  final MessageRole role;
  final DateTime timestamp;
  final bool isError;

  /// 로컬 쿼리 결과로 첨부된 링크들 (있으면 말풍선 아래 카드로 렌더링)
  final List<LinkItem> links;

  /// AI 호출 없이 기기에서 처리된 응답인지 (뱃지 표시용)
  final bool isLocal;

  /// AI 응답이 아직 흘러들어오는 중인지 (스트리밍).
  /// 텍스트가 일부 보이더라도 이 동안은 다음 질문을 받지 않는다.
  final bool isStreaming;

  /// 조건에 맞는 전체 개수 (links는 일부일 수 있음) — 정리 화면 안내용
  final int totalMatched;

  /// 이 결과를 정리 화면에서 이어 볼 때의 범위 (SortScope 키). null이면 버튼 없음
  final String? sortScope;

  const ChatMessage({
    required this.text,
    required this.role,
    required this.timestamp,
    this.isError = false,
    this.links = const [],
    this.isLocal = false,
    this.isStreaming = false,
    this.totalMatched = 0,
    this.sortScope,
  });

  bool get isUser => role == MessageRole.user;
  bool get hasLinks => links.isNotEmpty;
}

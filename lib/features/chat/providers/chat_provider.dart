import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:cloud_firestore/cloud_firestore.dart';
import '../models/chat_message.dart';
import '../../../core/constants/app_constants.dart';
import '../services/chat_query_parser.dart';
import '../services/chat_query_executor.dart';
import '../../hub/models/link_item.dart';
import '../../auth/providers/auth_provider.dart';
import '../../../shared/services/ai/ai_service.dart';
import '../../../shared/services/ai/ai_turn.dart';
import '../../../shared/services/analytics_service.dart';
import '../../../shared/services/ai/ai_prompts.dart';
import '../../hub/providers/hub_provider.dart';
export '../../../shared/providers/usage_limits_provider.dart';

String _todayString() {
  final now = DateTime.now();
  return '${now.year}-${now.month.toString().padLeft(2, '0')}-${now.day.toString().padLeft(2, '0')}';
}

String _monthString() => _todayString().substring(0, 7);

/// 오늘 사용한 챗봇 횟수 (날짜 바뀌면 자동 0)
///
/// 로컬 쿼리로 처리된 질문은 여기 포함되지 않는다 — 서버를 거치지
/// 않으므로 한도를 소모하지 않는다.
final chatDailyUsageProvider = StreamProvider<int>((ref) {
  // 계정 전환 시 새 사용자 문서를 구독하도록 watch
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(0);
  return FirebaseFirestore.instance.doc('users/${user.uid}').snapshots().map((
    doc,
  ) {
    final data = doc.data() ?? {};
    final lastDate = data['lastUsageDate'] as String? ?? '';
    if (lastDate != _todayString()) return 0;
    return data['dailyUsage'] as int? ?? 0;
  });
});

/// 이번 달 사용한 횟수 (달 바뀌면 자동 0)
final chatMonthlyUsageProvider = StreamProvider<int>((ref) {
  final user = ref.watch(currentUserProvider);
  if (user == null) return Stream.value(0);
  return FirebaseFirestore.instance.doc('users/${user.uid}').snapshots().map((
    doc,
  ) {
    final data = doc.data() ?? {};
    final lastMonth = data['lastUsageMonth'] as String? ?? '';
    if (lastMonth != _monthString()) return 0;
    return data['monthlyUsage'] as int? ?? 0;
  });
});

// DB허브 연동 여부
final hubInjectedProvider = StateProvider<bool>((ref) => false);

class ChatNotifier extends Notifier<List<ChatMessage>> {
  /// 대화 히스토리 (일반 대화용, 회사 중립 형식)
  final List<AiTurn> _history = [];

  @override
  List<ChatMessage> build() {
    // 계정이 바뀌면(로그아웃 포함) 이전 사용자의 대화 내용과 링크 캐시가
    // 남지 않도록 전부 초기화한다.
    ref.watch(currentUserProvider);
    _history.clear();
    return [];
  }

  // 슬라이딩 윈도우: 최대 10턴(20 메시지) 유지 → 토큰 비용 절감
  static const int _maxHistoryTurns = 10;

  List<AiTurn> get _trimmedHistory {
    if (_history.length <= _maxHistoryTurns * 2) return List.from(_history);
    return List.from(_history.sublist(_history.length - _maxHistoryTurns * 2));
  }

  /// 링크 목록 — DB허브와 같은 저장소(폰 목록)를 쓴다. 서버를 다시 묻지 않는다.
  /// 예전엔 챗봇이 따로 300개를 서버에서 읽고 5분 캐시를 들고 있었다.
  Future<List<LinkItem>> _links({bool forceRefresh = false}) async {
    final repo = ref.read(linkRepositoryProvider);
    if (repo == null) return const [];
    if (forceRefresh) {
      await repo.refresh();
    } else {
      await repo.ensureStarted();
    }
    return repo.items;
  }

  /// AI 응답을 스트리밍으로 받아 마지막 말풍선을 계속 갱신하고,
  /// 완성된 전체 텍스트를 돌려준다.
  Future<String> _streamAnswer({
    required String prompt,
    required List<AiTurn> history,
    List<LinkItem> links = const [],
  }) async {
    var answer = '';
    await for (final partial in AiService.chatStream(
      prompt: prompt,
      history: history,
    )) {
      answer = partial;
      _replaceLast(
        ChatMessage(
          text: answer,
          role: MessageRole.bot,
          timestamp: DateTime.now(),
          isStreaming: true,
        ),
      );
    }
    _replaceLast(
      ChatMessage(
        text: answer,
        role: MessageRole.bot,
        timestamp: DateTime.now(),
        links: links,
      ),
    );
    return answer;
  }

  Future<void> sendMessage(String text) async {
    if (text.trim().isEmpty) return;
    // 이전 응답이 아직 생성 중이면 받지 않는다. 받으면 _replaceLast가
    // 엉뚱한 말풍선을 덮어쓴다.
    if (ref.read(isChatLoadingProvider)) return;

    // 사용자 메시지 + 로딩 표시
    state = [
      ...state,
      ChatMessage(
        text: text,
        role: MessageRole.user,
        timestamp: DateTime.now(),
      ),
      ChatMessage(text: '', role: MessageRole.bot, timestamp: DateTime.now()),
    ];

    try {
      final query = ChatQueryParser.parse(text);

      // ── ① 로컬에서 완결 가능한 질문 (목록/개수/최근/검색) ──
      // 네트워크 호출 없음 → 비용 0원, 한도 미차감, 환각 불가
      if (query.isLocal) {
        final result = ChatQueryExecutor.run(query, await _links());
        AnalyticsService.chatQuery(local: true, results: result.links.length);
        _replaceLast(
          ChatMessage(
            text: result.text,
            role: MessageRole.bot,
            timestamp: DateTime.now(),
            links: result.links,
            isLocal: true,
            totalMatched: result.totalMatched,
            sortScope: result.links.isEmpty ? null : query.sortScope,
          ),
        );
        return;
      }

      // ── ② 요약·설명 요청: 관련 링크만 추려서 LLM에 전달 ──
      // 전체 목록을 통째로 보내지 않으므로 토큰이 극적으로 줄어든다
      if (query.needsLlm) {
        final result = ChatQueryExecutor.run(query, await _links());
        AnalyticsService.chatQuery(local: false, results: result.links.length);
        if (result.isEmpty) {
          _replaceLast(
            ChatMessage(
              text: result.text,
              role: MessageRole.bot,
              timestamp: DateTime.now(),
              isLocal: true,
            ),
          );
          return;
        }
        await _streamAnswer(
          prompt: AiPrompts.hubSummarize(
            question: text,
            linksText: _formatLinks(result.links),
            subject: query.subjectId == null
                ? null
                : HubCategory.fromId(query.subjectId!).label,
          ),
          history: const [],
          links: result.links,
        );
        return;
      }

      // ── ③ 일반 대화 → 기존 LLM 경로 ──
      final answer = await _streamAnswer(
        prompt: text,
        history: _trimmedHistory,
      );
      _history
        ..add(AiTurn.user(text))
        ..add(AiTurn.assistant(answer));
    } catch (e) {
      _replaceLast(
        ChatMessage(
          text: '오류가 발생했어요: ${e.toString()}',
          role: MessageRole.bot,
          timestamp: DateTime.now(),
          isError: true,
        ),
      );
    }
  }

  /// 챗봇 결과에서 고른 링크만 AI로 묶어 정리 (처리 버튼 '✨ 요약') — 1회 차감
  Future<void> summarizeLinks(List<LinkItem> links) async {
    if (links.isEmpty || ref.read(isChatLoadingProvider)) return;
    final picked = links.take(20).toList(); // 토큰 상한 (질문 요약과 같은 20개)
    final question = '고른 링크 ${picked.length}개를 묶어서 정리해줘';
    state = [
      ...state,
      ChatMessage(text: question, role: MessageRole.user, timestamp: DateTime.now()),
      ChatMessage(text: '', role: MessageRole.bot, timestamp: DateTime.now()),
    ];
    try {
      AnalyticsService.chatQuery(local: false, results: picked.length);
      await _streamAnswer(
        prompt: AiPrompts.hubSummarize(
            question: question, linksText: _formatLinks(picked)),
        history: const [],
        links: picked,
      );
    } catch (e) {
      _replaceLast(ChatMessage(
        text: '오류가 발생했어요: ${e.toString()}',
        role: MessageRole.bot,
        timestamp: DateTime.now(),
        isError: true,
      ));
    }
  }

  /// 마지막(로딩 중) 메시지를 실제 응답으로 교체
  void _replaceLast(ChatMessage msg) {
    if (state.isEmpty) return;
    final updated = List<ChatMessage>.from(state);
    updated[updated.length - 1] = msg;
    state = updated;
  }

  /// LLM에 넘길 링크 텍스트 포맷 (요약 요청 시에만 사용)
  static String _formatLinks(List<LinkItem> links) {
    return links
        .map((l) {
          final isInbox = l.category == 'memo' || l.category == 'capture';
          final parts = <String>[
            '[${l.category}] ${l.title}',
            '  저장일: ${l.createdAt.year}-${l.createdAt.month}-${l.createdAt.day}',
            // 메모·캡처는 URL이 없거나 Storage 주소라 AI에 쓸모가 없다 — 본문을 대신 준다
            if (!isInbox) '  URL: ${l.url}',
            if (isInbox && (l.description ?? '').isNotEmpty)
              '  내용: ${l.description!.length > 400 ? l.description!.substring(0, 400) : l.description}',
          ];
          if (l.summary != null && l.summary!.isNotEmpty) {
            parts.add('  요약: ${l.summary}');
          }
          if (l.notes != null && l.notes!.isNotEmpty) {
            parts.add('  메모: ${l.notes}');
          }
          if (l.tags.isNotEmpty) parts.add('  태그: ${l.tags.join(', ')}');
          return parts.join('\n');
        })
        .join('\n\n');
  }

  /// DB허브 연동 — 링크를 미리 불러와 캐시에 채운다.
  ///
  /// 예전에는 링크 전체를 대화 히스토리에 주입했으나, 슬라이딩 윈도우가
  /// 10턴 뒤 그 내용을 잘라내면서 봇이 없는 링크를 지어내는 문제가 있었다.
  /// 이제는 히스토리를 오염시키지 않고 로컬 캐시만 갱신한다.
  Future<void> injectHubContext() async {
    final links = await _links(forceRefresh: true);

    if (links.isEmpty) {
      state = [
        ...state,
        ChatMessage(
          text: 'DB허브에 저장된 링크가 없어요.\n먼저 링크를 저장해보세요!',
          role: MessageRole.bot,
          timestamp: DateTime.now(),
          isLocal: true,
        ),
      ];
      return;
    }

    ref.read(hubInjectedProvider.notifier).state = true;

    final cats = <String, int>{};
    for (final l in links) {
      cats[l.category] = (cats[l.category] ?? 0) + 1;
    }
    final catSummary = cats.entries
        .map((e) => '${e.key} ${e.value}개')
        .join(', ');

    state = [
      ...state,
      ChatMessage(
        text:
            '📚 DB허브 ${links.length}개 링크 연동 완료!\n($catSummary)\n\n'
            '이런 걸 물어보세요:\n'
            '• "이번 주 관심 분포 정리해줘"\n'
            '• "유튜브 관련 링크 정리해줘" (유튜브 운영·제작 이야기)\n'
            '• "지난주에 유튜브에서 저장한 링크 보여줘"\n'
            '• "11월 3일부터 10일까지 저장한 링크"',
        role: MessageRole.bot,
        timestamp: DateTime.now(),
        isLocal: true,
      ),
    ];
  }

  void reset() {
    _history.clear();
    state = [];
    ref.read(hubInjectedProvider.notifier).state = false;
  }
}

final chatProvider = NotifierProvider<ChatNotifier, List<ChatMessage>>(
  ChatNotifier.new,
);

final isChatLoadingProvider = Provider<bool>((ref) {
  final msgs = ref.watch(chatProvider);
  if (msgs.isEmpty) return false;
  final last = msgs.last;
  return last.role == MessageRole.bot &&
      (last.text.isEmpty || last.isStreaming);
});

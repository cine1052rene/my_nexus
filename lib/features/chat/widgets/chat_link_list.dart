import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';
import '../../../core/constants/app_constants.dart';
import '../../hub/models/link_item.dart';
import '../../hub/providers/hub_provider.dart';
import '../../hub/screens/sort_screen.dart';
import '../../hub/services/link_bulk_actions.dart';
import '../providers/chat_provider.dart';

/// 챗봇 응답에 첨부되는 링크 카드 목록.
///
/// 로컬 쿼리가 찾아낸 링크를 텍스트로 나열하면 URL을 복사해야 해서
/// 불편하다. 탭하면 바로 열리는 카드로 보여준다.
///
/// 1.2.0: 기기 처리 결과에는 체크 + 처리 버튼(분류·📌·AI 요약·지우기)을 붙인다.
/// 기본은 전부 선택 — 체크를 끄면 그 링크만 빠진다.
class ChatLinkList extends ConsumerStatefulWidget {
  final List<LinkItem> links;
  final bool showActions;
  final int totalMatched;
  final String? sortScope;
  const ChatLinkList({
    super.key,
    required this.links,
    this.showActions = false,
    this.totalMatched = 0,
    this.sortScope,
  });

  @override
  ConsumerState<ChatLinkList> createState() => _ChatLinkListState();
}

class _ChatLinkListState extends ConsumerState<ChatLinkList> {
  final Set<String> _off = {}; // 체크를 끈 것
  final Set<String> _gone = {}; // 지운 것 (말풍선에서 숨김)

  List<LinkItem> get _visible =>
      widget.links.where((l) => !_gone.contains(l.id)).toList();
  List<LinkItem> get _chosen =>
      _visible.where((l) => !_off.contains(l.id)).toList();

  /// 처리 직후 최신 상태(분류·보관)로 버튼 문구를 맞추기 위해 저장소 값을 우선 쓴다
  LinkItem _fresh(LinkItem l) {
    final repo = ref.read(linkRepositoryProvider);
    return repo?.items.where((x) => x.id == l.id).firstOrNull ?? l;
  }

  void _toast(String msg) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(
        behavior: SnackBarBehavior.floating,
        duration: const Duration(milliseconds: 1500),
        content: Text(msg),
      ));

  @override
  Widget build(BuildContext context) {
    ref.watch(allLinksProvider); // 분류·보관이 바뀌면 다시 그린다
    final visible = _visible;
    if (visible.isEmpty) return const SizedBox.shrink();
    final chosen = _chosen.map(_fresh).toList();
    return Padding(
      padding: const EdgeInsets.only(top: 8, left: 38),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          for (final link in visible)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: Row(children: [
                if (widget.showActions)
                  SizedBox(
                    width: 30,
                    child: Checkbox(
                      value: !_off.contains(link.id),
                      visualDensity: VisualDensity.compact,
                      onChanged: (_) => setState(() => _off.contains(link.id)
                          ? _off.remove(link.id)
                          : _off.add(link.id)),
                    ),
                  ),
                Expanded(child: _ChatLinkTile(link: _fresh(link))),
              ]),
            ),
          if (widget.showActions) _actions(chosen),
        ],
      ),
    );
  }

  Widget _actions(List<LinkItem> chosen) {
    final none = chosen.isEmpty;
    final allKept = !none && chosen.every((l) => l.keep);
    final more = widget.totalMatched - widget.links.length;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Wrap(spacing: 6, runSpacing: 6, children: [
        _chip('🏷️ 분류', none, () async {
          final i = await LinkBulkActions.pickIntent(context);
          if (i == null) return;
          await LinkBulkActions.setIntent(ref, chosen, i);
          _toast('${chosen.length}개를 ${LinkIntent.labels[i]}(으)로 정리했어요');
        }),
        _chip(allKept ? '📌 해제' : '📌 보관', none, () async {
          await LinkBulkActions.setKeep(ref, chosen, !allKept);
          _toast(allKept ? '보관을 해제했어요' : '${chosen.length}개를 📌 오래 보관했어요');
        }),
        _chip('✨ 요약 · AI 1회', none,
            () => ref.read(chatProvider.notifier).summarizeLinks(chosen),
            color: const Color(0xFFFFF4D6), fg: const Color(0xFF8A5A00)),
        _chip('🗑️ 지우기', none, () async {
          final ok = await LinkBulkActions.confirmAndDelete(context, ref, chosen);
          if (ok) setState(() => _gone.addAll(chosen.map((l) => l.id)));
        }, color: const Color(0xFFFDECEC), fg: const Color(0xFFC0392B)),
        if (widget.sortScope != null)
          _chip(more > 0 ? '🗂️ 전체 ${widget.totalMatched}개 정리' : '🗂️ 정리 화면', false,
              () => SortScreen.open(context, scope: widget.sortScope)),
      ]),
      Padding(
        padding: const EdgeInsets.only(top: 4),
        child: Text(
          none ? '체크한 링크가 없어요' : '체크한 ${chosen.length}개에 적용돼요',
          style: TextStyle(fontSize: 10.5, color: Colors.grey[500]),
        ),
      ),
    ]);
  }

  Widget _chip(String label, bool disabled, VoidCallback onTap,
      {Color color = const Color(0xFFEFEDFF), Color fg = const Color(0xFF4B44C9)}) {
    return Opacity(
      opacity: disabled ? 0.4 : 1,
      child: Material(
        color: color,
        borderRadius: BorderRadius.circular(14),
        child: InkWell(
          borderRadius: BorderRadius.circular(14),
          onTap: disabled ? null : onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 6),
            child: Text(label, style: TextStyle(fontSize: 12, color: fg)),
          ),
        ),
      ),
    );
  }
}

class _ChatLinkTile extends StatelessWidget {
  final LinkItem link;
  const _ChatLinkTile({required this.link});

  Future<void> _open() async {
    final uri = Uri.tryParse(link.url);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
  }

  @override
  Widget build(BuildContext context) {
    final cat = HubCategory.fromId(link.category);
    final thumb = link.displayThumbnail;

    return InkWell(
      onTap: _open,
      borderRadius: BorderRadius.circular(12),
      child: Container(
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
          border: Border.all(color: const Color(0xFFE8E8F0)),
        ),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            // 썸네일 (없으면 카테고리 이모지)
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox(
                width: 56,
                height: 42,
                child: thumb.isNotEmpty
                    ? Image.network(
                        thumb,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            _EmojiThumb(emoji: cat.emoji),
                      )
                    : _EmojiThumb(emoji: cat.emoji),
              ),
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(
                    link.title.isNotEmpty ? link.title : link.url,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 12,
                      fontWeight: FontWeight.w600,
                      height: 1.3,
                    ),
                  ),
                  const SizedBox(height: 3),
                  Row(
                    children: [
                      Text(
                        [
                          '${cat.emoji} ${cat.label}',
                          if (link.intent != null) LinkIntent.labels[link.intent]!,
                          if (link.keep) '📌',
                        ].join(' · '),
                        style: TextStyle(fontSize: 10, color: Colors.grey[600]),
                      ),
                      if (link.tags.isNotEmpty) ...[
                        const SizedBox(width: 6),
                        Flexible(
                          child: Text(
                            link.tags.take(2).map((t) => '#$t').join(' '),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              fontSize: 10,
                              color: Colors.grey[500],
                            ),
                          ),
                        ),
                      ],
                    ],
                  ),
                ],
              ),
            ),
            const Icon(Icons.open_in_new, size: 14, color: Color(0xFFAAAAAA)),
          ],
        ),
      ),
    );
  }
}

class _EmojiThumb extends StatelessWidget {
  final String emoji;
  const _EmojiThumb({required this.emoji});

  @override
  Widget build(BuildContext context) {
    return Container(
      color: const Color(0xFFF2F2F7),
      alignment: Alignment.center,
      child: Text(emoji, style: const TextStyle(fontSize: 18)),
    );
  }
}

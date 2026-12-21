import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/link_item.dart';
import '../services/intent_suggester.dart';
import '../services/link_bulk_actions.dart';
import 'hub_item_opener.dart';
import 'save_feedback.dart';
import '../../../core/constants/app_constants.dart';

const _purple = Color(0xFF6C63FF);

/// 정리 화면의 '한 장씩' 모드 — 카드 하나, 버튼 한 번에 다음으로.
/// 분류하면 목록(분류 안 됨)에서 빠지므로 자연히 다음 카드가 온다.
class SortCardView extends ConsumerWidget {
  final List<LinkItem> items; // 건너뛴 것·처리한 것 제외
  final int total;
  final int skippedCount;
  final ValueChanged<LinkItem> onSkip;
  final ValueChanged<LinkItem> onHandled;
  final VoidCallback onRestartSkipped;
  const SortCardView({
    super.key,
    required this.items,
    required this.total,
    required this.skippedCount,
    required this.onSkip,
    required this.onHandled,
    required this.onRestartSkipped,
  });

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (items.isEmpty) {
      return Center(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          Text(skippedCount == 0 ? '🎉 다 정리했어요' : '건너뛴 $skippedCount개만 남았어요',
              style: TextStyle(fontSize: 15, color: Colors.grey[700])),
          if (skippedCount > 0) ...[
            const SizedBox(height: 12),
            FilledButton.tonal(
                onPressed: onRestartSkipped, child: const Text('건너뛴 것 다시 보기')),
          ],
        ]),
      );
    }
    final l = items.first;
    final cat = HubCategory.fromId(l.category);
    final rec = IntentSuggester.suggest(l);
    final thumb = l.displayThumbnail;

    Future<void> intent(String i) async {
      onHandled(l); // 바로 다음 카드로 (저장은 뒤에서)
      await LinkBulkActions.setIntent(ref, [l], i);
    }

    return ListView(padding: const EdgeInsets.all(16), children: [
      Text('남은 ${items.length}개 / 전체 $total개',
          textAlign: TextAlign.center,
          style: TextStyle(fontSize: 12, color: Colors.grey[600])),
      const SizedBox(height: 10),
      Card(
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
        child: InkWell(
          onTap: () => openHubItem(context, l),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            AspectRatio(
              aspectRatio: 16 / 9,
              child: thumb.isEmpty
                  ? ColoredBox(
                      color: const Color(0xFFF2F2F7),
                      child: Center(
                          child: Text(cat.emoji, style: const TextStyle(fontSize: 48))))
                  : Image.network(thumb,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => ColoredBox(
                          color: const Color(0xFFF2F2F7),
                          child: Center(
                              child: Text(cat.emoji,
                                  style: const TextStyle(fontSize: 48))))),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
              child: Text(l.title.isEmpty ? l.url : l.title,
                  maxLines: 3,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(14, 0, 14, 12),
              child: Text(
                [
                  '${cat.emoji} ${cat.label}',
                  '${SaveFeedback.ago(l.createdAt)} 저장',
                  if (l.status == LinkStatus.unseen) '안 봄',
                  '눌러서 열기',
                ].join(' · '),
                style: TextStyle(fontSize: 11.5, color: Colors.grey[600]),
              ),
            ),
          ]),
        ),
      ),
      const SizedBox(height: 14),
      GridView.count(
        crossAxisCount: 3,
        shrinkWrap: true,
        physics: const NeverScrollableScrollPhysics(),
        mainAxisSpacing: 8,
        crossAxisSpacing: 8,
        childAspectRatio: 2.4,
        children: [
          for (final e in LinkIntent.labels.entries)
            _btn(e.value, () => intent(e.key), highlight: e.key == rec),
          _btn(l.keep ? '📌 보관 중' : '📌 보관',
              () => LinkBulkActions.setKeep(ref, [l], !l.keep),
              highlight: l.keep),
          _btn('🗑️ 지우기', () async {
            if (await LinkBulkActions.confirmAndDelete(context, ref, [l])) {
              onHandled(l);
            }
          }, danger: true),
          _btn('⏭️ 건너뛰기', () => onSkip(l)),
          _btn('⏸️ 그만', () => Navigator.of(context).maybePop()),
        ],
      ),
      const SizedBox(height: 10),
      Text(
        rec == null
            ? '분류를 누르면 다음 카드로 넘어가요'
            : '보라색 = 제목으로 추천한 분류 · 누르면 다음 카드로',
        textAlign: TextAlign.center,
        style: TextStyle(fontSize: 11.5, color: Colors.grey[500]),
      ),
    ]);
  }

  Widget _btn(String label, VoidCallback onTap,
      {bool highlight = false, bool danger = false}) {
    return Material(
      color: danger
          ? const Color(0xFFFDECEC)
          : highlight
              ? _purple
              : const Color(0xFFF2F2F7),
      borderRadius: BorderRadius.circular(10),
      child: InkWell(
        borderRadius: BorderRadius.circular(10),
        onTap: onTap,
        child: Center(
          child: Text(label,
              style: TextStyle(
                fontSize: 13,
                fontWeight: highlight ? FontWeight.w700 : FontWeight.w500,
                color: danger
                    ? const Color(0xFFC0392B)
                    : highlight
                        ? Colors.white
                        : Colors.black87,
              )),
        ),
      ),
    );
  }
}

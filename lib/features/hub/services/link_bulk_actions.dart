import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import '../../../shared/services/analytics_service.dart';

/// 여러 링크를 한 번에 처리 (챗봇 결과·정리 화면 공용).
/// 지우기는 확인 → 바로 숨김 → 5초 되돌리기 → 그 뒤 서버에서 삭제.
class LinkBulkActions {
  LinkBulkActions._();

  static Future<void> setIntent(
      WidgetRef ref, List<LinkItem> items, String intent) async {
    await ref
        .read(linkRepositoryProvider)
        ?.updateMany(items.map((l) => l.id), {'intent': intent});
    AnalyticsService.bulkAction(action: 'intent_$intent', count: items.length);
  }

  static Future<void> setKeep(
      WidgetRef ref, List<LinkItem> items, bool keep) async {
    await ref
        .read(linkRepositoryProvider)
        ?.updateMany(items.map((l) => l.id), {'keep': keep});
    AnalyticsService.bulkAction(action: keep ? 'keep' : 'unkeep', count: items.length);
  }

  /// 확인 창 → 지우기(5초 되돌리기). 지웠으면 true
  static Future<bool> confirmAndDelete(
    BuildContext context,
    WidgetRef ref,
    List<LinkItem> items,
  ) async {
    if (items.isEmpty) return false;
    final kept = items.where((l) => l.keep).length;
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: Text('${items.length}개를 지울까요?'),
        content: Text(kept == 0
            ? '지운 뒤 5초 안에 되돌릴 수 있어요.'
            : '📌 오래 보관 표시한 $kept개도 함께 지워져요.\n지운 뒤 5초 안에 되돌릴 수 있어요.'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('취소')),
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: const Text('지우기', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok != true || !context.mounted) return false;

    final repo = ref.read(linkRepositoryProvider);
    final notifier = ref.read(hubNotifierProvider.notifier);
    repo?.hideLocally(items.map((l) => l.id));
    var undone = false;
    final messenger = ScaffoldMessenger.of(context);
    messenger.hideCurrentSnackBar();
    messenger
        .showSnackBar(SnackBar(
          behavior: SnackBarBehavior.floating,
          duration: const Duration(seconds: 5),
          content: Text('${items.length}개를 지웠어요'),
          action: SnackBarAction(
            label: '되돌리기',
            onPressed: () {
              undone = true;
              repo?.restoreLocally(items);
            },
          ),
        ))
        .closed
        .then((_) async {
      if (undone) return;
      for (final l in items) {
        await notifier.deleteLink(l.id);
      }
    });
    AnalyticsService.bulkAction(action: 'delete', count: items.length);
    return true;
  }

  /// 분류 고르기 (아래에서 올라오는 시트)
  static Future<String?> pickIntent(BuildContext context, {String? suggested}) {
    return showModalBottomSheet<String>(
      context: context,
      builder: (sheetCtx) => SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, children: [
          const Padding(
            padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: Text('어떤 분류로 할까요?',
                style: TextStyle(fontSize: 15, fontWeight: FontWeight.w700)),
          ),
          for (final e in LinkIntent.labels.entries)
            ListTile(
              title: Text(e.value),
              trailing: e.key == suggested
                  ? const Text('추천',
                      style: TextStyle(color: Color(0xFF6C63FF), fontSize: 12))
                  : null,
              onTap: () => Navigator.pop(sheetCtx, e.key),
            ),
          const SizedBox(height: 8),
        ]),
      ),
    );
  }
}

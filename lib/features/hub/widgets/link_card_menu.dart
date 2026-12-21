import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import '../../../shared/services/analytics_service.dart';

/// 링크 카드의 ⋮ 메뉴와 📌 오래 보관 토글 (link_card.dart 500줄 제한으로 분리)
/// 📌 오래 보관 켜고 끄기 — 오래돼도 자동 정리에서 빠진다
void toggleKeep(BuildContext context, LinkItem item) {
  final next = !item.keep;
  ProviderScope.containerOf(context, listen: false)
      .read(hubNotifierProvider.notifier)
      .setFields(item.id, {'keep': next});
  AnalyticsService.keepToggled(keep: next, via: 'menu');
  ScaffoldMessenger.of(context).showSnackBar(SnackBar(
    behavior: SnackBarBehavior.floating,
    duration: const Duration(milliseconds: 1500),
    content: Text(next ? '📌 오래 보관으로 표시했어요 · 자동 정리에서 빠져요' : '오래 보관을 해제했어요'),
  ));
}

class LinkCardMenu extends StatelessWidget {
  final bool keep;
  final VoidCallback onKeep;
  final VoidCallback onShare;
  final VoidCallback onEdit;
  final VoidCallback onDelete;
  final VoidCallback onCurate;
  final double iconSize;
  final Color? iconColor;
  const LinkCardMenu({super.key,
    required this.keep,
    required this.onKeep,
    required this.onShare,
    required this.onEdit,
    required this.onDelete,
    required this.onCurate,
    this.iconSize = 18,
    this.iconColor,
  });

  @override
  Widget build(BuildContext context) => PopupMenuButton<String>(
    iconSize: iconSize,
    padding: EdgeInsets.zero,
    icon: Icon(Icons.more_vert, size: iconSize, color: iconColor),
    onSelected: (v) {
      if (v == 'keep')   onKeep();
      if (v == 'share')  onShare();
      if (v == 'curate') onCurate();
      if (v == 'edit')   onEdit();
      if (v == 'delete') onDelete();
    },
    itemBuilder: (_) => [
      PopupMenuItem(value: 'keep', child: Text(keep ? '📌 보관 해제' : '📌 오래 보관')),
      const PopupMenuItem(value: 'share',  child: Text('📤 공유')),
      const PopupMenuItem(value: 'curate', child: Text('🎓 큐레이션')),
      const PopupMenuItem(value: 'edit',   child: Text('✏️ 수정')),
      const PopupMenuItem(value: 'delete', child: Text('🗑️ 삭제')),
    ],
  );
}

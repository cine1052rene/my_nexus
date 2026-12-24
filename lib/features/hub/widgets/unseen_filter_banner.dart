import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../providers/hub_provider.dart';

/// '안 본 것만' 필터가 켜져 있을 때 목록 위에 뜨는 띠.
///
/// 아이콘 색만 바뀌면 필터가 켜진 줄 모르고 링크가 사라진 것으로 오해한다
/// (12-24 실제 신고). 몇 개 중 몇 개를 보는지 알려주고 바로 끌 수 있게 한다.
class UnseenFilterBanner extends ConsumerWidget {
  const UnseenFilterBanner({super.key});

  static const _purple = Color(0xFF6C63FF);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!ref.watch(hubUnseenOnlyProvider)) return const SizedBox.shrink();
    final category = ref.watch(hubCategoryProvider);
    final total = ref.watch(linksStreamProvider(category)).valueOrNull?.length;
    final shown = ref.watch(filteredLinksProvider).valueOrNull?.length;
    final count =
        total == null || shown == null ? '' : ' · $shown개 / 전체 $total개';

    return Material(
      color: _purple.withValues(alpha: 0.10),
      child: Padding(
        padding: const EdgeInsets.only(left: 16, right: 4),
        child: Row(children: [
          const Icon(Icons.visibility, size: 18, color: _purple),
          const SizedBox(width: 8),
          Expanded(
            child: Text('안 본 것만 보는 중$count',
                style: const TextStyle(
                    fontSize: 13, fontWeight: FontWeight.w600, color: _purple)),
          ),
          TextButton(
            onPressed: () =>
                ref.read(hubUnseenOnlyProvider.notifier).state = false,
            child: const Text('전체 보기',
                style: TextStyle(fontWeight: FontWeight.w700, color: _purple)),
          ),
        ]),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../../../core/constants/app_constants.dart';

// ── 카테고리 아이콘 바 (출처별) ───────────────────────────────────
class CategoryIconBar extends StatelessWidget {
  final String selected;
  final void Function(String id) onSelect;
  /// 보여줄 순서대로 ([HubCategory.filterOrder])
  final List<HubCategory> categories;

  const CategoryIconBar({
    super.key,
    required this.selected,
    required this.onSelect,
    required this.categories,
  });

  // 출처별 브랜드 컬러
  static const _colors = <String, Color>{
    'all':       Color(0xFF6C63FF),
    'youtube':   Color(0xFFFF0000),
    'instagram': Color(0xFFE1306C),
    'threads':   Color(0xFF101010),
    'tiktok':    Color(0xFFEE1D52),
    'facebook':  Color(0xFF1877F2),
    'twitter':   Color(0xFF000000),
    'naver':     Color(0xFF03C75A),
    'github':    Color(0xFF24292F),
    'etc':       Color(0xFF607D8B),
  };

  // Material 아이콘 (브랜드 아이콘 없는 경우 대체)
  static const _icons = <String, IconData>{
    'all':       Icons.apps,
    'youtube':   Icons.play_circle_filled,
    'instagram': Icons.camera_alt,
    'tiktok':    Icons.music_note,
    'github':    Icons.code,
    'etc':       Icons.link,
  };

  // 브랜드 텍스트 아이콘 (Material 아이콘 없는 경우)
  static const _labels = <String, String>{
    'threads':  '@',
    'facebook': 'f',
    'twitter':  'X',
    'naver':    'N',
  };

  Widget _iconWidget(String id, bool isSelected) {
    final color = isSelected
        ? (_colors[id] ?? const Color(0xFF6C63FF))
        : const Color(0xFFBDBDBD);

    // 브랜드 텍스트 아이콘
    if (_labels.containsKey(id)) {
      return Text(
        _labels[id]!,
        style: TextStyle(
          fontSize: id == 'twitter' ? 16 : 18,
          fontWeight: FontWeight.w900,
          color: color,
          height: 1.1,
        ),
      );
    }

    // Material 아이콘
    return Icon(_icons[id] ?? Icons.label_outline, size: 20, color: color);
  }

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: categories.map((cat) {
          final isSelected = selected == cat.id;
          final color = _colors[cat.id] ?? const Color(0xFF6C63FF);
          // 길게 누르면 분류 이름
          return Tooltip(
            message: cat.label,
            child: GestureDetector(
            onTap: () => onSelect(cat.id),
            behavior: HitTestBehavior.opaque,
            child: AnimatedContainer(
              duration: const Duration(milliseconds: 150),
              // 간격 축소 (12-01): 좌우 여백 3+10 → 1+7
              margin: const EdgeInsets.symmetric(horizontal: 1),
              padding: const EdgeInsets.symmetric(horizontal: 7, vertical: 6),
              decoration: BoxDecoration(
                color: isSelected ? color.withValues(alpha: 0.12) : Colors.transparent,
                borderRadius: BorderRadius.circular(8),
              ),
              child: _iconWidget(cat.id, isSelected),
            ),
          ),
          );
        }).toList(),
      ),
    );
  }
}

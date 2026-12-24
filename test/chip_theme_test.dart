import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/core/theme/app_theme.dart';

void main() {
  testWidgets('칩 글자색 — 선택 안 됨은 어둡게, 선택됨은 흰색', (t) async {
    await t.pumpWidget(MaterialApp(
      theme: AppTheme.light,
      home: Scaffold(
        body: Column(children: [
          ChoiceChip(label: const Text('off'), selected: false, onSelected: (_) {}),
          ChoiceChip(label: const Text('on'), selected: true, onSelected: (_) {}),
          FilterChip(label: const Text('foff'), selected: false, onSelected: (_) {}),
        ]),
      ),
    ));
    await t.pumpAndSettle();
    Color? c(String s) => t.widget<RichText>(find.descendant(
        of: find.text(s), matching: find.byType(RichText))).text.style?.color;
    expect(c('off'), AppTheme.chipText);
    expect(c('foff'), AppTheme.chipText);
    expect(c('on'), Colors.white);
  });
}

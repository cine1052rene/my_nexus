import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/features/hub/models/link_item.dart';
import 'package:my_nexus/features/hub/services/title_repair.dart';

LinkItem _l(String title, String url, String category) => LinkItem(
      id: 'x', url: url, title: title, category: category,
      createdAt: DateTime(2026, 11, 1));

void main() {
  test('기본 제목은 복구 대상', () {
    expect(TitleRepair.hasPlaceholderTitle(
        _l('YouTube 영상', 'https://youtu.be/abc', 'youtube')), isTrue);
    expect(TitleRepair.hasPlaceholderTitle(
        _l('Instagram', 'https://instagram.com/p/x', 'instagram')), isTrue);
    expect(TitleRepair.hasPlaceholderTitle(
        _l('blog.example.com', 'https://blog.example.com/a', 'etc')), isTrue);
    expect(TitleRepair.hasPlaceholderTitle(
        _l('', 'https://youtu.be/abc', 'youtube')), isTrue);
  });

  test('분류가 바뀌어도 예전 임시 제목은 대상', () {
    expect(TitleRepair.hasPlaceholderTitle(
        _l('Twitter/X', 'https://www.rodemtax.com/calc', 'etc')), isTrue);
  });

  test('진짜 제목·메모·캡처는 건드리지 않음', () {
    expect(TitleRepair.hasPlaceholderTitle(
        _l('김치찌개 레시피', 'https://youtu.be/abc', 'youtube')), isFalse);
    expect(TitleRepair.hasPlaceholderTitle(
        _l('메모', '', 'memo')), isFalse);
    expect(TitleRepair.hasPlaceholderTitle(
        _l('캡처', 'https://storage/x', 'capture')), isFalse);
  });
}


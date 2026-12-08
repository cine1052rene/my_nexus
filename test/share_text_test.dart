import 'package:flutter_test/flutter_test.dart';
import 'package:my_nexus/features/chat/models/chat_message.dart';
import 'package:my_nexus/features/hub/models/link_item.dart';
import 'package:my_nexus/shared/services/share_text.dart';

LinkItem _l(String cat, {String title = '', String url = '', String? desc, String? notes}) =>
    LinkItem(id: 'x', title: title, url: url, category: cat,
        description: desc, notes: notes, createdAt: DateTime(2026, 12, 1));

void main() {
  test('링크: 제목+주소, 개인 메모는 빠짐', () {
    final t = ShareText.forLink(_l('youtube',
        title: 'AI 드라마 만드는 법', url: 'https://youtu.be/abc', notes: '비밀'));
    expect(t, 'AI 드라마 만드는 법\nhttps://youtu.be/abc');
  });

  test('메모: 본문만, 캡처: 제목+글자', () {
    expect(ShareText.forLink(_l('memo', title: '첫줄', desc: '첫줄\n둘째줄')),
        '첫줄\n둘째줄');
    expect(ShareText.forLink(_l('capture', title: '루틴', desc: 'BHA 사용')),
        '루틴\n\nBHA 사용');
  });

  test('챗봇: 마크다운 제거 + 링크 번호 목록', () {
    final m = ChatMessage(
      text: '**지난주** 유튜브 2개예요',
      role: MessageRole.bot,
      timestamp: DateTime(2026, 12, 1),
      links: [
        _l('youtube', title: 'A', url: 'https://a.com'),
        _l('youtube', url: 'https://b.com'),
      ],
    );
    expect(ShareText.forChat(m),
        '지난주 유튜브 2개예요\n\n1. A\n   https://a.com\n2. https://b.com\n   https://b.com');
  });
}

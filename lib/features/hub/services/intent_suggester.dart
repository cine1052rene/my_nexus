import '../models/link_item.dart';

/// 제목·설명·태그만 보고 분류를 추천한다 (기기 처리, 무료).
/// 확실할 때만 추천하고 애매하면 null — 틀린 추천은 정리를 더 느리게 만든다.
class IntentSuggester {
  IntentSuggester._();

  static const Map<String, List<String>> _words = {
    LinkIntent.cook: [
      '레시피', '요리', '만들기', '만드는 법', '만드는법', '황금', '볶음', '찌개', '국물',
      '반찬', '에어프라이어', '베이킹', '쿠킹', '밀프렙', '도시락', '파스타', '김치',
      'recipe', 'cooking', '집밥', '양념', '디저트',
    ],
    LinkIntent.buy: [
      '쿠팡', 'coupang', '스마트스토어', 'smartstore', '최저가', '할인', '핫딜', '구매',
      '내돈내산', '언박싱', '추천템', '11번가', '무신사', '올리브영', '알리', 'temu',
      '가격', '쇼핑', '제품 리뷰', '사용 후기', 'amazon',
    ],
    LinkIntent.study: [
      '강의', '공부', '강좌', '튜토리얼', 'tutorial', '배우기', '개념', '노하우', '가이드',
      '코딩', '영어', '자격증', 'how to', '방법', '사용법', '설정법', '프롬프트', '꿀팁',
    ],
    LinkIntent.summary: ['뉴스', '기사', '속보', '발표', '이슈', '소식', '브리핑'],
  };

  static String? suggest(LinkItem l) {
    final text = [l.title, l.description ?? '', l.tags.join(' ')]
        .join(' ')
        .toLowerCase();
    String? best;
    var bestScore = 0;
    for (final e in _words.entries) {
      final score = e.value.where(text.contains).length;
      if (score > bestScore) {
        best = e.key;
        bestScore = score;
      }
    }
    return best;
  }
}

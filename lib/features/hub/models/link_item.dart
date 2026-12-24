import 'package:cloud_firestore/cloud_firestore.dart';
import '../../../shared/services/link_metadata_service.dart';
import '../../../shared/utils/youtube_utils.dart';

class LinkItem {
  final String id;
  final String url;
  final String title;
  final String? description;
  final String? thumbnailUrl;
  final String category;   // HubCategory.id
  final List<String> tags;
  final String? summary;   // 요약 메모
  final String? notes;     // 주석/개인 메모
  final DateTime createdAt;
  final DateTime? updatedAt;

  /// 중복 판별 키 ([canonicalLinkKey]). 1.1.0 이전 항목은 백필로 채움
  final String? urlKey;

  /// 소화 상태 — [LinkStatus]. null = 1.1.0 이전에 저장된 항목(legacy)
  final String? status;

  /// 저장한 이유 — [LinkIntent]. null = 고르지 않음
  final String? intent;

  /// 📌 오래 보관 — 분류와 별개. true면 오래돼도 자동 정리 대상에서 빠진다
  final bool keep;

  const LinkItem({
    required this.id,
    required this.url,
    required this.title,
    this.description,
    this.thumbnailUrl,
    required this.category,
    this.tags = const [],
    this.summary,
    this.notes,
    required this.createdAt,
    this.updatedAt,
    this.urlKey,
    this.status,
    this.intent,
    this.keep = false,
  });

  // YouTube 여부 판단
  bool get isYouTube =>
      url.contains('youtube.com') || url.contains('youtu.be');

  // TikTok 여부 판단
  bool get isTikTok => url.contains('tiktok.com');

  // YouTube 비디오 ID 추출 (쇼츠 포함 — youtube_utils 단일 규칙 사용)
  String? get youTubeVideoId => isYouTube ? extractYoutubeId(url) : null;

  // YouTube 썸네일 URL — 저장된 값이 없어도 ID만으로 즉시 그린다.
  // 그래서 ID 규칙만 고치면 기존에 썸네일 없이 저장된 쇼츠도 바로 살아난다.
  String? get youTubeThumbnail {
    final vid = youTubeVideoId;
    return vid == null ? null : youtubeThumbnail(vid);
  }

  String get displayThumbnail => youTubeThumbnail ?? thumbnailUrl ?? '';

  factory LinkItem.fromFirestore(DocumentSnapshot doc) =>
      LinkItem.fromMap(doc.id, doc.data() as Map<String, dynamic>);

  /// 문서 내용(맵)으로 만들기 — 저장소가 부분 갱신을 기기 목록에 바로 반영할 때 쓴다
  factory LinkItem.fromMap(String id, Map<String, dynamic> d) {
    return LinkItem(
      id: id,
      url: d['url'] ?? '',
      title: d['title'] ?? '',
      description: d['description'],
      thumbnailUrl: d['thumbnailUrl'],
      category: _category(d),
      tags: List<String>.from(d['tags'] ?? []),
      summary: d['summary'],
      notes: d['notes'],
      createdAt: _time(d['createdAt']) ?? DateTime.now(),
      updatedAt: _time(d['updatedAt']),
      urlKey: d['urlKey'] as String?,
      status: d['status'] as String?,
      intent: LinkIntent.normalize(d['intent'] as String?),
      keep: d['keep'] == true,
    );
  }

  /// 깃허브 분류(1.2.0)가 생기기 전 '기타'로 저장된 깃허브 링크를 읽을 때 옮긴다.
  /// 구버전 앱이 앞으로 '기타'로 저장하는 것도 같이 잡혀서 서버 일괄 수정이 필요 없다.
  static String _category(Map<String, dynamic> d) {
    final c = d['category'] as String? ?? 'etc';
    if (c != 'etc') return c;
    return detectLinkCategory(d['url'] as String? ?? '') == 'github' ? 'github' : c;
  }

  /// Firestore Timestamp·DateTime 둘 다 받는다 (서버 시각이 아직 안 정해졌으면 null)
  static DateTime? _time(Object? v) => switch (v) {
        Timestamp t => t.toDate(),
        DateTime t => t,
        _ => null,
      };

  Map<String, dynamic> toFirestore() => {
    'url': url,
    'title': title,
    'description': description,
    'thumbnailUrl': thumbnailUrl,
    'category': category,
    'tags': tags,
    'summary': summary,
    'notes': notes,
    'createdAt': Timestamp.fromDate(createdAt),
    'updatedAt': updatedAt != null ? Timestamp.fromDate(updatedAt!) : null,
    if (urlKey != null) 'urlKey': urlKey,
    if (status != null) 'status': status,
    if (intent != null) 'intent': intent,
    'keep': keep, // false도 기록 — 편집 저장(update)에서 해제가 반영되도록
  };

  LinkItem copyWith({
    String? title,
    String? description,
    String? thumbnailUrl,
    String? category,
    List<String>? tags,
    String? summary,
    String? notes,
    String? status,
    String? intent,
    bool? keep,
  }) => LinkItem(
    id: id,
    url: url,
    title: title ?? this.title,
    description: description ?? this.description,
    thumbnailUrl: thumbnailUrl ?? this.thumbnailUrl,
    category: category ?? this.category,
    tags: tags ?? this.tags,
    summary: summary ?? this.summary,
    notes: notes ?? this.notes,
    createdAt: createdAt,
    updatedAt: DateTime.now(),
    urlKey: urlKey,
    status: status ?? this.status,
    intent: intent ?? this.intent,
    keep: keep ?? this.keep,
  );
}

/// 링크 소화 상태 (1.1.0). 저장 → 안 봄 → 봤음 → 적용함 / 버림
class LinkStatus {
  LinkStatus._();
  static const unseen = 'unseen';
  static const seen = 'seen';
  static const applied = 'applied';
  static const dropped = 'dropped';

  static const labels = {
    unseen: '안 봄',
    seen: '봤음',
    applied: '적용함',
    dropped: '버림',
  };
}

/// 저장한 이유 (1.2.0 개편) — 분류마다 나중에 정리되는 모양이 다르다.
/// 요리=레시피 카드, 확인=안 본 것 목록, 공부=핵심 3줄, 요약=한 줄, 살 것=상품 메모
class LinkIntent {
  LinkIntent._();
  static const cook = 'cook';
  static const check = 'check';
  static const study = 'study';
  static const summary = 'summary';
  static const buy = 'buy';

  static const labels = {
    cook: '🍳 요리',
    check: '👀 내용 확인',
    study: '📚 공부',
    summary: '📝 단순 요약',
    buy: '🛒 살 것',
  };

  /// 1.1.x에 저장된 옛 값 → 새 분류 (참고·해볼 것은 '내용 확인'으로 합침)
  static const _legacy = {'ref': check, 'try': check};

  static String? normalize(String? v) =>
      v == null ? null : (_legacy[v] ?? (labels.containsKey(v) ? v : null));
}

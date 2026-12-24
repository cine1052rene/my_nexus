import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import '../widgets/save_feedback.dart';
import 'inbox_saver.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/providers/feature_flags_provider.dart';
import '../../../shared/services/analytics_service.dart';
import '../../../shared/services/link_metadata_service.dart';
import '../../../shared/services/share_intent_service.dart';
import '../../../shared/utils/youtube_utils.dart';

/// 다른 앱에서 '공유 → MyNexus' 한 내용을 저장한다 (2026-12-01 hub_screen에서 분리).
///
/// 링크 → 기본 제목으로 즉시 저장 → 알림(중복이면 '이미 저장한 링크예요') →
/// 뒤에서 진짜 제목·썸네일·설명을 가져와 채운다.
/// 메모·캡처는 기능 스위치(config/features.captureInbox)가 켜져 있을 때만.
class ShareLinkSaver {
  final WidgetRef ref;
  final ScaffoldMessengerState messenger;

  /// 화면이 아직 살아 있는지 (저장 도중 화면이 닫혔으면 알림을 띄우지 않는다)
  final bool Function() isMounted;

  /// 저장한 항목 편집 창 열기
  final void Function(LinkItem) onEdit;

  ShareLinkSaver(
    this.ref,
    this.messenger, {
    required this.isMounted,
    required this.onEdit,
  });

  // 중복 진입 방지: 앱 전역 — 화면이 다시 만들어져도 유지
  static String? _lastSavedUrl;
  static DateTime? _lastSavedAt;

  Future<void> handle(SharedPayload p) async {
    if (p.kind == SharedKind.link) return _saveLink(p.value);
    // 스위치 값이 아직 안 왔을 수 있어 한 번 기다린다 (cold start 직후)
    final flags = await ref
        .read(featureFlagsProvider.future)
        .timeout(const Duration(seconds: 5), onTimeout: () => FeatureFlags.off);
    if (!isMounted()) return;
    if (!flags.captureInbox) {
      _toast(p.kind == SharedKind.image
          ? '이미지 저장은 아직 지원하지 않아요'
          : '링크가 없는 글은 저장하지 않아요');
      return;
    }
    if (p.kind == SharedKind.memo) {
      final saved = await InboxSaver.saveMemo(ref, p.value);
      if (isMounted()) {
        _toast(saved == null ? '저장 실패 😢' : '📝 메모 저장됨: ${saved.title}');
      }
      return;
    }
    _toast('🖼️ 캡처 저장 중… (글자 읽는 중)', seconds: 10);
    try {
      final saved = await InboxSaver.saveCapture(ref, p.value);
      if (isMounted()) _toast('🖼️ 캡처 저장됨: ${saved.title}');
    } catch (_) {
      if (isMounted()) _toast('캡처 저장 실패 😢');
    }
  }

  void _toast(String msg, {int seconds = 2}) {
    messenger.hideCurrentSnackBar();
    messenger.showSnackBar(SnackBar(
      content: Text(msg),
      behavior: SnackBarBehavior.floating,
      duration: Duration(seconds: seconds),
    ));
  }

  Future<void> _saveLink(String url) async {
    // 같은 URL이 30초 안에 다시 들어오면 무시
    // (삼성 One UI 등에서 공유 이벤트가 늦게 두 번 오는 경우)
    final now = DateTime.now();
    if (url == _lastSavedUrl &&
        _lastSavedAt != null &&
        now.difference(_lastSavedAt!).inSeconds < 30) {
      return;
    }
    _lastSavedUrl = url;
    _lastSavedAt = now;

    final category = detectLinkCategory(url);
    final title = defaultTitle(url, category);
    String? thumbnail;
    // 유튜브 썸네일은 주소만으로 바로 만든다
    if (category == 'youtube') {
      final vid = extractYoutubeId(url);
      if (vid != null) thumbnail = youtubeThumbnail(vid);
    }

    // ① 기본 제목으로 즉시 저장
    final notifier = ref.read(hubNotifierProvider.notifier);
    final outcome = await notifier.quickAddLink(
      url: url, title: title, category: category, thumbnailUrl: thumbnail,
    );
    if (!isMounted()) return;

    if (outcome == null) {
      messenger.showSnackBar(const SnackBar(
        content: Text('저장 실패 😢'),
        backgroundColor: Colors.red,
        behavior: SnackBarBehavior.floating,
      ));
      return;
    }

    final saved = outcome.item;
    if (outcome.duplicate) {
      // 같은 콘텐츠가 이미 있다 — 새로 만들지 않고 언제 저장했는지 알려준다
      AnalyticsService.duplicateBlocked(via: 'share');
      SaveFeedback.duplicate(messenger,
          existing: saved, onView: () => onEdit(saved));
      return;
    }

    AnalyticsService.itemSaved(
        type: 'link', via: 'share', category: category, url: url);

    // ② 저장 완료 알림 + 저장 이유 칩
    SaveFeedback.saved(messenger,
        emoji: categoryEmoji(category),
        item: saved,
        onEdit: () => onEdit(saved),
        onIntent: (i) => notifier.setFields(saved.id, {'intent': i}),
        onKeep: (k) => notifier.setFields(saved.id, {'keep': k}));

    // ③ 뒤에서 진짜 제목·썸네일·설명 채우기
    _fillMetadata(saved, url, category);
  }

  /// 실패해도 무시 — 기본 제목으로 이미 저장돼 있다
  Future<void> _fillMetadata(LinkItem saved, String url, String category) async {
    try {
      final meta = await LinkMetadataService.fetch(url, category);
      final newTitle = meta.title;
      final newThumb = meta.thumbnailUrl ?? saved.thumbnailUrl;
      final newTags = List<String>.from(saved.tags);
      if (category == 'youtube' && newTitle != null) {
        final kw = YoutubeKeyword.detectFromTitle(newTitle);
        if (kw != null && !newTags.contains(kw.label)) newTags.add(kw.label);
      }

      // 바뀐 필드만 부분 갱신 — 전체 덮어쓰기는 그사이 고른 저장 이유·상태를 지운다
      final fields = <String, Object?>{
        if (newTitle != null && newTitle != saved.title) 'title': newTitle,
        if (newThumb != saved.thumbnailUrl) 'thumbnailUrl': newThumb,
        if (newTags.length != saved.tags.length) 'tags': newTags,
        if (meta.description != null) 'description': meta.description,
      };
      if (fields.isEmpty) return;
      final notifier = ref.read(hubNotifierProvider.notifier);
      await notifier.setFields(saved.id, fields);
      if (fields.containsKey('thumbnailUrl')) {
        notifier.persistThumbnail(saved.copyWith(thumbnailUrl: newThumb));
      }
    } catch (_) {}
  }

  /// 메타데이터를 받기 전 잠깐 보이는 제목
  static String defaultTitle(String url, String category) => switch (category) {
        'youtube' => 'YouTube 영상',
        'instagram' => 'Instagram',
        'threads' => 'Threads',
        'tiktok' => 'TikTok',
        'facebook' => 'Facebook',
        'twitter' => 'Twitter/X',
        'naver' => '네이버',
        _ => Uri.tryParse(url)?.host ?? url,
      };

  static String categoryEmoji(String category) => const {
        'youtube': '▶️',
        'instagram': '📸',
        'threads': '🧵',
        'tiktok': '🎵',
        'facebook': '👥',
        'twitter': '🐦',
        'naver': '🟢',
        'github': '🐙',
        'etc': '🔗',
      }[category] ??
      '🔗';
}

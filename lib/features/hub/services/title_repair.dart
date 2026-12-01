import 'package:flutter/foundation.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:shared_preferences/shared_preferences.dart';

import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import 'share_link_saver.dart';
import '../../../shared/services/link_metadata_service.dart';

/// 제목이 기본값('YouTube 영상', 'Instagram' …)으로 남은 항목을 앱 시작 때 고친다.
///
/// 공유로 저장하면 기본 제목으로 먼저 저장하고 진짜 제목은 뒤에서 가져온다.
/// 그 사이 앱이 닫히면 기본 제목이 그대로 남는다 (12-01 집계: 743개 중 32개,
/// 11-30 저장분에도 발생). 제목이 없으면 검색·AI 정리가 그 링크를 못 찾는다.
///
/// - 앱 실행당 1번, 한 번에 최대 [_perRun]개 (네트워크·Microlink 하루 50회 한도 배려)
/// - 원본이 지워졌거나 비공개라 못 가져온 항목은 7일 동안 다시 시도하지 않는다
class TitleRepair {
  TitleRepair._();

  static const _perRun = 30;
  static const _retryAfter = Duration(days: 7);
  static bool _ranThisSession = false;

  /// 분류가 나중에 바뀌어도 알아보도록 모든 플랫폼의 임시 제목 (12-01: 트위터로 잘못
  /// 분류됐던 일반 사이트에 'Twitter/X'가 남아 있었다)
  static const _placeholders = {
    'YouTube 영상', 'Instagram', 'Threads', 'TikTok', 'Facebook', 'Twitter/X', '네이버',
  };

  /// 기본 제목인가 — 저장 직후의 임시 제목 또는 주소의 도메인 그대로
  static bool hasPlaceholderTitle(LinkItem l) {
    if (l.category == 'memo' || l.category == 'capture' || l.url.isEmpty) {
      return false;
    }
    final t = l.title.trim();
    return t.isEmpty ||
        _placeholders.contains(t) ||
        t == ShareLinkSaver.defaultTitle(l.url, l.category);
  }

  static Future<int> runOnce(WidgetRef ref) async {
    if (_ranThisSession) return 0;
    final repo = ref.read(linkRepositoryProvider);
    if (repo == null) return 0; // 로그인 전이면 다음 기회에
    _ranThisSession = true;
    try {
      await repo.ensureStarted();
      final prefs = await SharedPreferences.getInstance();
      final key = 'title_repair_tried_${repo.uid}';
      // 저장 형식: "링크id|시도시각ms"
      final tried = <String, int>{};
      for (final e in prefs.getStringList(key) ?? const <String>[]) {
        final p = e.split('|');
        if (p.length == 2) tried[p[0]] = int.tryParse(p[1]) ?? 0;
      }
      final now = DateTime.now();
      final cutoff = now.subtract(_retryAfter).millisecondsSinceEpoch;
      // 방금 저장해서 아직 제목을 가져오는 중인 항목은 건드리지 않는다
      final fresh = now.subtract(const Duration(minutes: 2));

      final targets = repo.items
          .where(hasPlaceholderTitle)
          .where((l) => l.createdAt.isBefore(fresh))
          .where((l) => (tried[l.id] ?? 0) < cutoff)
          .take(_perRun)
          .toList();
      if (targets.isEmpty) return 0;

      final notifier = ref.read(hubNotifierProvider.notifier);
      var fixed = 0;
      for (final l in targets) {
        final meta = await LinkMetadataService.fetch(l.url, l.category);
        final fields = <String, Object?>{
          if (meta.title != null && meta.title != l.title) 'title': meta.title,
          if ((l.thumbnailUrl ?? '').isEmpty && meta.thumbnailUrl != null)
            'thumbnailUrl': meta.thumbnailUrl,
          if ((l.description ?? '').isEmpty && meta.description != null)
            'description': meta.description,
        };
        if (fields.containsKey('title')) {
          await notifier.setFields(l.id, fields);
          if (fields.containsKey('thumbnailUrl')) {
            notifier.persistThumbnail(
                l.copyWith(thumbnailUrl: meta.thumbnailUrl));
          }
          fixed++;
          tried.remove(l.id);
        } else {
          tried[l.id] = now.millisecondsSinceEpoch; // 못 가져옴 → 7일 뒤 재시도
        }
      }
      await prefs.setStringList(
          key, tried.entries.map((e) => '${e.key}|${e.value}').toList());
      debugPrint('TitleRepair: ${targets.length}개 시도, $fixed개 복구');
      return fixed;
    } catch (e) {
      debugPrint('TitleRepair failed: $e');
      return 0;
    }
  }
}


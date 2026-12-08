import 'package:share_plus/share_plus.dart';

import '../../features/chat/models/chat_message.dart';
import '../../features/hub/models/link_item.dart';
import '../utils/plain_text.dart';
import 'analytics_service.dart';

/// 공유 시트로 내보낼 글을 만든다 (DB허브 항목·챗봇 답변).
///
/// 카톡·메모앱 등 어디에 붙여도 읽히도록 일반 텍스트만 쓴다.
/// 개인 메모(notes)는 본인만 보는 내용이라 공유 글에 넣지 않는다.
class ShareText {
  ShareText._();

  static const _maxBody = 1500; // 캡처 OCR 글자가 길 때 자르는 기준

  /// DB허브 항목 1개
  static String forLink(LinkItem l) {
    final title = l.title.trim();
    final desc = (l.description ?? '').trim();
    switch (l.category) {
      case 'memo':
        // 메모는 본문이 곧 내용 (제목은 본문 첫 줄이라 중복)
        return _clip(desc.isNotEmpty ? desc : title);
      case 'capture':
        return [
          if (title.isNotEmpty) title,
          if (desc.isNotEmpty) _clip(desc),
        ].join('\n\n');
      default:
        return [
          if (title.isNotEmpty) title,
          l.url,
        ].join('\n');
    }
  }

  /// 챗봇 답변 — 본문 + 첨부 링크 목록
  static String forChat(ChatMessage m) {
    final body = stripMarkdown(m.text).trim();
    final links = m.links.where((l) => l.url.isNotEmpty).toList();
    final b = StringBuffer(body);
    if (links.isNotEmpty) {
      if (body.isNotEmpty) b.write('\n\n');
      for (var i = 0; i < links.length; i++) {
        final l = links[i];
        final t = l.title.trim();
        b.write('${i + 1}. ${t.isNotEmpty ? t : l.url}\n   ${l.url}');
        if (i < links.length - 1) b.write('\n');
      }
    }
    return b.toString();
  }

  static String _clip(String s) =>
      s.length <= _maxBody ? s : '${s.substring(0, _maxBody)}…';

  static Future<void> shareLink(LinkItem l) {
    AnalyticsService.itemShared(from: 'hub', type: l.category);
    return SharePlus.instance.share(ShareParams(
      text: forLink(l),
      subject: l.title.trim().isEmpty ? null : l.title.trim(),
    ));
  }

  static Future<void> shareChat(ChatMessage m) {
    AnalyticsService.itemShared(from: 'chat', type: 'answer');
    return SharePlus.instance.share(ShareParams(text: forChat(m)));
  }
}

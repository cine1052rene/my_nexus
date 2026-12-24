import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import 'link_status_widgets.dart';
import 'save_feedback.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/utils/tag_utils.dart';
import '../../../shared/utils/youtube_utils.dart';
import '../../../shared/services/link_metadata_service.dart';
import '../../../shared/services/analytics_service.dart';
import '../../../shared/widgets/quick_action_fields.dart';

class AddLinkSheet extends ConsumerStatefulWidget {
  final LinkItem? editItem;
  final String? initialUrl;
  const AddLinkSheet({super.key, this.editItem, this.initialUrl});

  @override
  ConsumerState<AddLinkSheet> createState() => _AddLinkSheetState();
}

class _AddLinkSheetState extends ConsumerState<AddLinkSheet> {
  final _urlCtrl     = TextEditingController();
  final _titleCtrl   = TextEditingController();
  final _summaryCtrl = TextEditingController();
  final _notesCtrl   = TextEditingController();
  final _tagsCtrl    = TextEditingController();

  String  _category     = 'etc';
  String? _ytKeywordId;      // 선택된 YouTube 키워드 ID
  bool    _loading      = false;
  String? _fetchedThumb;
  String? _fetchedDesc;      // og:description (1.1.0부터 저장)
  String? _status;           // 편집 시 상태
  String? _intent;           // 편집 시 분류
  bool _keep = false;        // 편집 시 📌 오래 보관

  bool get _isEdit => widget.editItem != null;

  @override
  void initState() {
    super.initState();
    if (widget.editItem != null) {
      final e = widget.editItem!;
      _urlCtrl.text     = e.url;
      _titleCtrl.text   = e.title;
      _summaryCtrl.text = e.summary ?? '';
      _notesCtrl.text   = e.notes ?? '';
      _tagsCtrl.text    = e.tags.join(', ');
      _category         = e.category;
      _fetchedThumb     = e.thumbnailUrl;
      _status           = e.status;
      _intent           = e.intent;
      _keep             = e.keep;
      // 기존 태그에서 YouTube 키워드 복원
      if (_category == 'youtube') {
        for (final kw in YoutubeKeyword.all_list) {
          if (e.tags.contains(kw.label)) { _ytKeywordId = kw.id; break; }
        }
      }
    } else if (widget.initialUrl != null) {
      _urlCtrl.text = widget.initialUrl!;
      WidgetsBinding.instance.addPostFrameCallback((_) => _fetchMetadata());
    }
  }

  @override
  void dispose() {
    _urlCtrl.dispose(); _titleCtrl.dispose();
    _summaryCtrl.dispose(); _notesCtrl.dispose(); _tagsCtrl.dispose();
    super.dispose();
  }

  Future<void> _fetchMetadata() async {
    final url = _urlCtrl.text.trim();
    if (url.isEmpty) return;
    setState(() => _loading = true);

    // URL로 판별되는 플랫폼이면 카테고리를 맞춘다. 판별이 안 되면('etc')
    // 사용자가 이미 고른 카테고리를 덮어쓰지 않는다.
    final detected = detectLinkCategory(url);
    final category = detected == 'etc' ? _category : detected;

    // 예전엔 틱톡이면 아무것도 가져오지 않고 'TikTok 영상'으로 끝냈다.
    final meta = await LinkMetadataService.fetch(url, category);
    if (!mounted) return;

    final title = meta.title;
    if (title != null && _titleCtrl.text.isEmpty) _titleCtrl.text = title;
    if (category == 'youtube' && title != null) _applyYoutubeKeyword(title);
    if (meta.thumbnailUrl != null) _fetchedThumb = meta.thumbnailUrl;
    if (meta.description != null) _fetchedDesc = meta.description;

    if (_titleCtrl.text.isEmpty) {
      final vid = extractYoutubeId(url);
      if (vid != null) _titleCtrl.text = 'YouTube 영상 ($vid)';
    }

    setState(() { _category = category; _loading = false; });
  }

  /// 제목에서 YouTube 키워드 자동 감지 후 적용
  void _applyYoutubeKeyword(String title) {
    final kw = YoutubeKeyword.detectFromTitle(title);
    if (kw != null) {
      _ytKeywordId = kw.id;
      _syncYtKeywordToTags(kw.id);
    }
  }

  /// 선택한 YouTube 키워드를 태그에 반영 (기존 yt 키워드 태그 교체)
  void _syncYtKeywordToTags(String? kwId) {
    final tags = parseTags(_tagsCtrl.text);
    // 기존 YouTube 키워드 태그 제거
    for (final k in YoutubeKeyword.all_list) tags.remove(k.label);
    // 새 키워드 추가
    if (kwId != null) {
      final kw = YoutubeKeyword.all_list
          .cast<YoutubeKeyword?>()
          .firstWhere((k) => k?.id == kwId, orElse: () => null);
      if (kw != null) tags.insert(0, kw.label);
    }
    _tagsCtrl.text = tags.join(', ');
  }

  Future<void> _save() async {
    if (_titleCtrl.text.isEmpty || _urlCtrl.text.isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('URL과 제목을 입력해주세요')));
      return;
    }
    final tags = parseTags(_tagsCtrl.text);
    final notifier = ref.read(hubNotifierProvider.notifier);
    String? err;

    if (widget.editItem != null) {
      err = await notifier.updateLink(widget.editItem!.copyWith(
        title: _titleCtrl.text, category: _category,
        thumbnailUrl: _fetchedThumb,
        summary: _summaryCtrl.text.isEmpty ? null : _summaryCtrl.text,
        notes: _notesCtrl.text.isEmpty ? null : _notesCtrl.text,
        tags: tags,
        description: _fetchedDesc,
        status: _status,
        intent: _intent,
        keep: _keep,
      ));
    } else {
      // 같은 콘텐츠를 이미 저장했으면 먼저 알려준다
      final dup = await notifier.findDuplicate(_urlCtrl.text.trim());
      if (!mounted) return;
      if (dup != null && !await _confirmDuplicate(dup)) return;
      AnalyticsService.itemSaved(
          type: 'link', via: 'manual', category: _category,
          url: _urlCtrl.text.trim());
      err = await notifier.addLink(
        url: _urlCtrl.text.trim(), title: _titleCtrl.text.trim(),
        category: _category, thumbnailUrl: _fetchedThumb,
        description: _fetchedDesc,
        summary: _summaryCtrl.text.isEmpty ? null : _summaryCtrl.text,
        notes: _notesCtrl.text.isEmpty ? null : _notesCtrl.text,
        tags: tags,
      );
    }

    if (!mounted) return;
    if (err != null) {
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('오류: $err')));
    } else {
      Navigator.pop(context);
    }
  }

  /// 이미 저장한 링크면 그래도 저장할지 묻는다 (true = 저장 진행)
  Future<bool> _confirmDuplicate(LinkItem dup) async {
    AnalyticsService.duplicateBlocked(via: 'manual');
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('이미 저장한 링크예요'),
        content: Text('${SaveFeedback.ago(dup.createdAt)} 저장\n${dup.title}'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('취소')),
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: const Text('그래도 저장')),
        ],
      ),
    );
    return ok == true;
  }

  @override
  Widget build(BuildContext context) {
    return DraggableScrollableSheet(
      initialChildSize: 0.92, minChildSize: 0.5, maxChildSize: 0.98,
      expand: false,
      builder: (_, ctrl) => Container(
        decoration: const BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        child: Column(children: [
          Container(margin: const EdgeInsets.only(top: 10), width: 40, height: 4,
              decoration: BoxDecoration(color: Colors.grey[300], borderRadius: BorderRadius.circular(2))),
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 16, 20, 0),
            child: Row(children: [
              Text(widget.editItem == null ? '🔗 링크 추가' : '✏️ 링크 수정',
                  style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w800)),
              const Spacer(),
              TextButton(onPressed: _save,
                  child: const Text('저장', style: TextStyle(fontWeight: FontWeight.w700))),
            ]),
          ),
          const Divider(),
          Expanded(
            child: ListView(
              controller: ctrl,
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 40),
              children: [
                // URL
                Row(children: [
                  Expanded(child: TextField(
                      controller: _urlCtrl,
                      // 편집 중에는 URL을 잠근다. 주소가 바뀌면 사실상 다른
                      // 링크라 새로 추가하는 편이 맞다.
                      // 단 '가져오기'는 남겨둔다 — 자동 수집이 실패해 제목·
                      // 썸네일이 비었을 때 여기서 다시 시도할 수 있어야 한다.
                      readOnly: _isEdit,
                      decoration: InputDecoration(
                          labelText: _isEdit ? '🔗 URL (수정 불가)' : '🔗 URL',
                          hintText: 'https://...',
                          filled: _isEdit,
                          fillColor:
                              _isEdit ? Colors.grey.withOpacity(0.08) : null),
                      keyboardType: TextInputType.url)),
                  const SizedBox(width: 8),
                  ElevatedButton(
                    onPressed: _loading ? null : _fetchMetadata,
                    style: ElevatedButton.styleFrom(
                        padding: const EdgeInsets.symmetric(horizontal: 12)),
                    child: _loading
                        ? const SizedBox(width: 16, height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Text('가져오기'),
                  ),
                ]),
                const SizedBox(height: 12),
                ClearableTextField(
                    controller: _titleCtrl, labelText: '📌 제목 *'),
                const SizedBox(height: 12),
                if (_isEdit)
                  LinkStatusPicker(
                    status: _status,
                    intent: _intent,
                    onStatus: (s) => setState(() => _status = s),
                    onIntent: (i) => setState(() => _intent = i),
                    keep: _keep,
                    onKeep: (k) => setState(() => _keep = k),
                  ),

                // 카테고리
                const Text('카테고리',
                    style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey)),
                const SizedBox(height: 6),
                Wrap(
                  spacing: 6,
                  runSpacing: 6,
                  children: HubCategory.all_list.skip(1)
                      // 메모·캡처는 링크 분류가 아니다 — 그 항목을 편집할 때만 보인다
                      .where((c) => !HubCategory.inboxIds.contains(c.id) || c.id == _category)
                      .map((cat) {
                    final sel = _category == cat.id;
                    return ChoiceChip(
                      label: Text(
                        '${cat.emoji} ${cat.label}',
                        style: TextStyle(
                          fontSize: 13,
                          color: sel ? const Color(0xFF6C63FF) : Colors.black87,
                          fontWeight: sel ? FontWeight.w700 : FontWeight.normal,
                        ),
                      ),
                      selected: sel,
                      selectedColor: const Color(0xFFEDE9FF),
                      checkmarkColor: const Color(0xFF6C63FF),
                      backgroundColor: Colors.grey.shade100,
                      side: BorderSide(
                        color: sel
                            ? const Color(0xFF6C63FF)
                            : Colors.grey.shade300,
                        width: sel ? 1.5 : 1.0,
                      ),
                      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                      onSelected: (_) => setState(() {
                        _category = cat.id;
                        if (cat.id != 'youtube') _ytKeywordId = null;
                      }),
                    );
                  }).toList(),
                ),
                const SizedBox(height: 12),

                // YouTube 키워드 (유튜브 카테고리 선택 시만 표시)
                if (_category == 'youtube') ...[
                  const Text('YouTube 키워드 (선택)',
                      style: TextStyle(fontSize: 12, fontWeight: FontWeight.w600, color: Colors.grey)),
                  const SizedBox(height: 6),
                  Wrap(
                    spacing: 6, runSpacing: 6,
                    children: YoutubeKeyword.all_list.map((kw) {
                      final sel = _ytKeywordId == kw.id;
                      return ChoiceChip(
                        label: Text('${kw.emoji} ${kw.label}'),
                        selected: sel,
                        onSelected: (v) => setState(() {
                          _ytKeywordId = v ? kw.id : null;
                          _syncYtKeywordToTags(_ytKeywordId);
                        }),
                      );
                    }).toList(),
                  ),
                  const SizedBox(height: 12),
                ],

                TextField(controller: _summaryCtrl, maxLines: 4,
                    decoration: const InputDecoration(
                        labelText: '📋 요약 메모', hintText: '영상/링크 내용 요약...')),
                const SizedBox(height: 12),
                TextField(controller: _notesCtrl, maxLines: 3,
                    decoration: const InputDecoration(
                        labelText: '💬 주석', hintText: '개인 메모, 아이디어...')),
                const SizedBox(height: 12),
                HashtagTextField(
                    controller: _tagsCtrl,
                    labelText: '🏷️ 태그',
                    hintText: '#뜨개질 #초보  또는  뜨개질, 초보'),
              ],
            ),
          ),
        ]),
      ),
    );
  }
}

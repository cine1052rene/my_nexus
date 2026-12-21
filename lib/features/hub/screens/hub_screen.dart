import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import '../widgets/link_card.dart';
import 'sort_screen.dart';
import '../widgets/add_link_sheet.dart';
import '../widgets/curation_sheet.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/services/share_intent_service.dart';
import '../../../shared/providers/feature_flags_provider.dart';
import '../services/share_link_saver.dart';
import '../services/title_repair.dart';

class HubScreen extends ConsumerStatefulWidget {
  const HubScreen({super.key});

  @override
  ConsumerState<HubScreen> createState() => _HubScreenState();
}

class _HubScreenState extends ConsumerState<HubScreen> {
  bool _searchActive = false;
  final _searchCtrl = TextEditingController();


  @override
  void initState() {
    super.initState();
    // Cold start (앱이 종료됐다가 공유로 실행) — getSharedText 경로
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      final p = await ShareIntentService.getSharedPayload();
      if (p != null && mounted) _handleShared(p);
      // 제목이 기본값으로 남은 항목 자가 복구 (앱 실행당 1번, 뒤에서)
      if (mounted) TitleRepair.runOnce(ref);
    });
    // Warm start (앱이 백그라운드에 있다가 공유로 복귀) — listener 경로
    ShareIntentService.listen((p) {
      if (mounted) _handleShared(p);
    });
  }

  @override
  void dispose() {
    _searchCtrl.dispose();
    super.dispose();
  }

  void _openSearch() {
    setState(() => _searchActive = true);
  }

  void _closeSearch() {
    setState(() => _searchActive = false);
    _searchCtrl.clear();
    ref.read(hubSearchProvider.notifier).state = '';
  }

  /// 공유받은 내용 저장 — 실제 처리는 ShareLinkSaver
  void _handleShared(SharedPayload p) => ShareLinkSaver(
        ref,
        ScaffoldMessenger.of(context),
        isMounted: () => mounted,
        onEdit: _openEditSheet,
      ).handle(p);

  /// 당겨서 새로고침 = 서버와 전체 다시 맞추기 (다른 기기 변경·삭제 반영)
  Future<void> _sync() async {
    final repo = ref.read(linkRepositoryProvider);
    if (repo == null) return;
    final n = await repo.refresh();
    if (!mounted) return;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(SnackBar(
        content: Text('동기화 완료 · 항목 $n개'),
        behavior: SnackBarBehavior.floating,
        duration: const Duration(seconds: 2),
      ));
  }

  void _openEditSheet(LinkItem item) => showModalBottomSheet(
    context: context, isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => AddLinkSheet(editItem: item),
  );

  void _openCurationSheet(LinkItem item) => showModalBottomSheet(
    context: context, isScrollControlled: true,
    backgroundColor: Colors.transparent,
    builder: (_) => CurationSheet(
      item: item,
      // 부모 context(HubScreen)에서 스낵바 표시 → context 항상 유효
      onSaved: () {
        ScaffoldMessenger.of(context)
          ..hideCurrentSnackBar()
          ..showSnackBar(const SnackBar(
            content: Text('📚 마이룸에 저장됐어요!'),
            behavior: SnackBarBehavior.floating,
            duration: Duration(seconds: 2),
          ));
      },
    ),
  );

  Future<void> _confirmDelete(LinkItem item) async {
    final ok = await showDialog<bool>(
      context: context,
      builder: (dialogCtx) => AlertDialog(
        title: const Text('삭제'),
        content: const Text('이 링크를 삭제할까요?'),
        actions: [
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, false),
              child: const Text('취소')),
          TextButton(
              onPressed: () => Navigator.pop(dialogCtx, true),
              child: const Text('삭제', style: TextStyle(color: Colors.red))),
        ],
      ),
    );
    if (ok == true && mounted) {
      ref.read(hubNotifierProvider.notifier).deleteLink(item.id);
    }
  }

  IconData _viewModeIcon(HubViewMode m) => switch (m) {
    HubViewMode.grid    => Icons.grid_view,
    HubViewMode.compact => Icons.format_list_bulleted,
    _                   => Icons.view_agenda_outlined,
  };

  @override
  Widget build(BuildContext context) {
    final category = ref.watch(hubCategoryProvider);
    final links    = ref.watch(filteredLinksProvider);
    final viewMode = ref.watch(hubViewModeProvider);

    return Scaffold(
      appBar: AppBar(
        // 검색 활성화 시 title → TextField
        title: _searchActive
            ? TextField(
                controller: _searchCtrl,
                autofocus: true,
                decoration: const InputDecoration(
                  hintText: '제목, 요약, 태그 검색...',
                  border: InputBorder.none,
                ),
                onChanged: (v) =>
                    ref.read(hubSearchProvider.notifier).state = v,
              )
            : const Text('📚 DB 허브'),
        actions: _searchActive
            // 검색 중: X 버튼만
            ? [
                IconButton(
                  icon: const Icon(Icons.close),
                  onPressed: _closeSearch,
                ),
              ]
            // 기본: 돋보기 + 뷰모드
            : [
                IconButton(
                  icon: Icon(ref.watch(hubUnseenOnlyProvider)
                      ? Icons.mark_email_unread
                      : Icons.mark_email_unread_outlined),
                  color: ref.watch(hubUnseenOnlyProvider)
                      ? const Color(0xFF6C63FF)
                      : null,
                  tooltip: '안 본 것만',
                  onPressed: () => ref
                      .read(hubUnseenOnlyProvider.notifier)
                      .update((v) => !v),
                ),
                IconButton(
                  icon: const Icon(Icons.checklist_rtl),
                  tooltip: '정리하기',
                  onPressed: () => SortScreen.open(context),
                ),
                IconButton(
                  icon: const Icon(Icons.search),
                  tooltip: '검색',
                  onPressed: _openSearch,
                ),
                PopupMenuButton<HubViewMode>(
                  icon: Icon(_viewModeIcon(viewMode)),
                  tooltip: '보기 방식',
                  onSelected: (m) =>
                      ref.read(hubViewModeProvider.notifier).state = m,
                  itemBuilder: (_) => [
                    _viewMenuItem(HubViewMode.list,    Icons.view_agenda_outlined, '카드 보기'),
                    _viewMenuItem(HubViewMode.grid,    Icons.grid_view,            '그리드 보기'),
                    _viewMenuItem(HubViewMode.compact, Icons.format_list_bulleted, '간략 보기'),
                  ],
                ),
              ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(36),
          child: _CategoryIconBar(
            selected: category,
            showInbox: ref.watch(captureInboxEnabledProvider),
            onSelect: (id) =>
                ref.read(hubCategoryProvider.notifier).state = id,
          ),
        ),
      ),
      body: Listener(
        // 화면 어디 터치해도 스낵바 즉시 닫힘
        // (PopupMenu의 모달 배리어가 위에 있으므로 팝업 열려 있을 때는 발동 안 함)
        onPointerDown: (_) =>
            ScaffoldMessenger.of(context).hideCurrentSnackBar(),
        behavior: HitTestBehavior.translucent,
        child: NotificationListener<ScrollStartNotification>(
          // 스크롤 시작 → 스낵바 닫힘
          onNotification: (_) {
            ScaffoldMessenger.of(context).hideCurrentSnackBar();
            return false;
          },
          child: links.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('오류: $e')),
            // 아래로 당기면 서버와 전체 동기화 (비어 있어도 당길 수 있게 스크롤 영역 유지)
            data: (items) => RefreshIndicator(
              onRefresh: _sync,
              child: items.isEmpty
                  ? ListView(children: [
                      SizedBox(
                          height: MediaQuery.of(context).size.height * 0.6,
                          child: _emptyView()),
                    ])
                  : viewMode == HubViewMode.grid
                      ? _GridBody(items: items, onEdit: _openEditSheet, onDelete: _confirmDelete, onCurate: _openCurationSheet)
                      : _ListBody(items: items, viewMode: viewMode,
                                  onEdit: _openEditSheet, onDelete: _confirmDelete, onCurate: _openCurationSheet),
            ),
          ),
        ),
      ),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: () => showModalBottomSheet(
          context: context, isScrollControlled: true,
          backgroundColor: Colors.transparent,
          builder: (_) => const AddLinkSheet(),
        ),
        icon: const Icon(Icons.add),
        label: const Text('링크 추가'),
      ),
    );
  }

  /// 비었을 때 안내 — 분류마다 무엇이 들어가는 곳인지 알려준다.
  /// (메모·캡처 아이콘을 '문서·이미지 링크'로 오해하기 쉬워서, 12-01)
  Widget _emptyView() {
    if (ref.watch(hubUnseenOnlyProvider)) {
      return const Center(child: Text('안 본 링크가 없어요 👏',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)));
    }
    final cat = ref.watch(hubCategoryProvider);
    final (emoji, title, sub) = switch (cat) {
      'memo' => ('📝', '메모가 아직 없어요',
          '카톡·메모장 등에서 링크 없는 글을\n공유 → MyNexus 하면 메모로 저장돼요'),
      'capture' => ('🖼️', '캡처가 아직 없어요',
          '갤러리에서 캡처·사진을 공유 → MyNexus 하면\n사진 속 글자까지 읽어서 저장해요'),
      'all' => ('🔗', '아직 저장된 링크가 없어요', '유튜브/카카오톡에서 공유 → MyNexus!'),
      _ => ('🔗', '${HubCategory.fromId(cat).label} 링크가 아직 없어요',
          '앱에서 공유 → MyNexus 하면 자동으로 분류돼요'),
    };
    return Center(
      child: Column(mainAxisAlignment: MainAxisAlignment.center, children: [
        Text(emoji, style: const TextStyle(fontSize: 56)),
        const SizedBox(height: 16),
        Text(title,
            style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600)),
        const SizedBox(height: 8),
        Text(sub,
            textAlign: TextAlign.center,
            style: TextStyle(color: Colors.grey[500], fontSize: 13, height: 1.5)),
      ]),
    );
  }

  PopupMenuItem<HubViewMode> _viewMenuItem(
      HubViewMode mode, IconData icon, String label) =>
      PopupMenuItem(
        value: mode,
        child: Row(children: [
          Icon(icon, size: 18),
          const SizedBox(width: 10),
          Text(label),
        ]),
      );
}

// ── 바디 위젯 (Scaffold body 분리) ─────────────────────────────
class _ListBody extends StatelessWidget {
  final List<LinkItem> items;
  final HubViewMode viewMode;
  final void Function(LinkItem) onEdit;
  final void Function(LinkItem) onDelete;
  final void Function(LinkItem) onCurate;
  const _ListBody({required this.items, required this.viewMode,
      required this.onEdit, required this.onDelete, required this.onCurate});

  @override
  Widget build(BuildContext context) => ListView.builder(
    physics: const AlwaysScrollableScrollPhysics(), // 항목이 적어도 당겨서 새로고침
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
    itemCount: items.length,
    itemBuilder: (_, i) => LinkCard(
      item: items[i], viewMode: viewMode,
      onEdit:   () => onEdit(items[i]),
      onDelete: () => onDelete(items[i]),
      onCurate: () => onCurate(items[i]),
    ),
  );
}

class _GridBody extends StatelessWidget {
  final List<LinkItem> items;
  final void Function(LinkItem) onEdit;
  final void Function(LinkItem) onDelete;
  final void Function(LinkItem) onCurate;
  const _GridBody({required this.items, required this.onEdit,
      required this.onDelete, required this.onCurate});

  @override
  Widget build(BuildContext context) => GridView.builder(
    physics: const AlwaysScrollableScrollPhysics(),
    padding: const EdgeInsets.fromLTRB(16, 16, 16, 100),
    gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
      crossAxisCount: 2,
      crossAxisSpacing: 10,
      mainAxisSpacing: 10,
      childAspectRatio: 1.0,
    ),
    itemCount: items.length,
    itemBuilder: (_, i) => LinkCard(
      item: items[i], viewMode: HubViewMode.grid,
      onEdit:   () => onEdit(items[i]),
      onDelete: () => onDelete(items[i]),
      onCurate: () => onCurate(items[i]),
    ),
  );
}

// ── 카테고리 아이콘 바 (출처별) ───────────────────────────────────
class _CategoryIconBar extends StatelessWidget {
  final String selected;
  final void Function(String id) onSelect;
  /// 메모·캡처 칩 표시 여부 (기능 스위치 config/features.captureInbox)
  final bool showInbox;

  const _CategoryIconBar({
    required this.selected,
    required this.onSelect,
    required this.showInbox,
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
    'etc':       Color(0xFF607D8B),
    'memo':      Color(0xFFF59E0B),
    'capture':   Color(0xFF0EA5E9),
  };

  // Material 아이콘 (브랜드 아이콘 없는 경우 대체)
  static const _icons = <String, IconData>{
    'all':       Icons.apps,
    'youtube':   Icons.play_circle_filled,
    'instagram': Icons.camera_alt,
    'tiktok':    Icons.music_note,
    'etc':       Icons.link,
    'memo':      Icons.sticky_note_2_outlined,
    'capture':   Icons.image_outlined,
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
    final cats = HubCategory.all_list
        .where((c) => showInbox || !HubCategory.inboxIds.contains(c.id))
        .toList();
    return SizedBox(
      height: 36,
      child: ListView(
        scrollDirection: Axis.horizontal,
        padding: const EdgeInsets.symmetric(horizontal: 6),
        children: cats.map((cat) {
          final isSelected = selected == cat.id;
          final color = _colors[cat.id] ?? const Color(0xFF6C63FF);
          // 길게 누르면 분류 이름 (아이콘만으로는 메모·캡처가 무엇인지 모름)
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

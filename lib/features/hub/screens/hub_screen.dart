import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import '../widgets/link_card.dart';
import 'sort_screen.dart';
import '../widgets/add_link_sheet.dart';
import '../widgets/category_icon_bar.dart';
import '../widgets/unseen_filter_banner.dart';
import '../widgets/curation_sheet.dart';
import '../../../core/constants/app_constants.dart';
import '../../../shared/services/share_intent_service.dart';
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
        content: Text(repo.syncFailed
            ? '서버에 연결하지 못했어요. 인터넷 연결을 확인해 주세요'
            : '동기화 완료 · 항목 $n개'),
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
                      ? Icons.visibility
                      : Icons.visibility_outlined),
                  color: ref.watch(hubUnseenOnlyProvider)
                      ? const Color(0xFF6C63FF)
                      : null,
                  tooltip: '안 본 것만 보기',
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
          child: CategoryIconBar(
            selected: category,
            categories: HubCategory.filterOrder(
                ref.watch(hubCategoryCountsProvider)),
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
          child: Column(children: [
            const UnseenFilterBanner(),
            Expanded(child: links.when(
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
          )),
          ]),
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

  /// 비었을 때 안내
  Widget _emptyView() {
    final repo = ref.read(linkRepositoryProvider);
    // 못 불러온 것을 '없어요'라고 하면 링크가 지워진 줄 안다 (12-24)
    final offline =
        repo != null && repo.syncFailed && repo.items.isEmpty;
    if (!offline && ref.watch(hubUnseenOnlyProvider)) {
      return const Center(child: Text('안 본 링크가 없어요 👏',
          style: TextStyle(fontSize: 16, fontWeight: FontWeight.w600)));
    }
    final cat = ref.watch(hubCategoryProvider);
    final (emoji, title, sub) = switch (cat) {
      _ when offline => ('📡', '서버에 연결하지 못했어요',
          '인터넷 연결을 확인해 주세요.\n연결되면 저장한 링크를 자동으로 불러와요'),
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

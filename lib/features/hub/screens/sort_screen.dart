import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/link_item.dart';
import '../providers/hub_provider.dart';
import '../services/intent_suggester.dart';
import '../services/link_bulk_actions.dart';
import '../widgets/save_feedback.dart';
import '../widgets/sort_card_view.dart';
import '../../../core/constants/app_constants.dart';

/// 정리 화면 (1.2.0) — 쌓인 링크를 분류·보관·지우기.
/// ① 목록: 체크박스로 여러 개를 한 번에 (많이 쌓인 사람용)
/// ② 한 장씩: 카드 하나씩 보고 버튼 한 번에 다음으로
class SortScreen extends ConsumerStatefulWidget {
  /// 처음 보여줄 범위 — [SortScope] 키 (기본: 분류 안 된 것)
  final String initialScope;
  const SortScreen({super.key, this.initialScope = SortScope.unclassified});

  static Future<void> open(BuildContext context, {String? scope}) =>
      Navigator.of(context).push(MaterialPageRoute(
          builder: (_) =>
              SortScreen(initialScope: scope ?? SortScope.unclassified)));

  @override
  ConsumerState<SortScreen> createState() => _SortScreenState();
}

/// 정리 범위
class SortScope {
  SortScope._();
  static const unclassified = 'none';
  static const unseen = 'unseen';
  static const keep = 'keep';
  static const all = 'all';

  static Map<String, String> get labels => {
        unclassified: '🏷️ 분류 안 됨',
        unseen: '👀 안 본 것',
        all: '전체',
        ...LinkIntent.labels,
        keep: '📌 보관',
      };

  static bool matches(LinkItem l, String scope) => switch (scope) {
        unclassified => l.intent == null,
        unseen => l.status == LinkStatus.unseen,
        keep => l.keep,
        all => true,
        _ => l.intent == scope,
      };
}

class _SortScreenState extends ConsumerState<SortScreen> {
  late String _scope = widget.initialScope;
  bool _cardMode = false;
  bool _oldestFirst = false;
  final Set<String> _selected = {};
  final Set<String> _skipped = {}; // 한 장씩: 건너뛴 것 (이번에만)
  final Set<String> _handled = {}; // 한 장씩: 이번에 처리한 것 (전체·안 본 것 범위에서도 넘어가게)

  List<LinkItem> _items(List<LinkItem> all) {
    final list = all.where((l) => SortScope.matches(l, _scope)).toList();
    if (_oldestFirst) {
      list.sort((a, b) => a.createdAt.compareTo(b.createdAt));
    }
    return list;
  }

  @override
  Widget build(BuildContext context) {
    final async = ref.watch(allLinksProvider);
    final all = async.value ?? const <LinkItem>[];
    final items = _items(all);
    // 목록에서 사라진 항목(분류됨·지워짐)은 선택에서도 뺀다
    _selected.retainAll(items.map((l) => l.id));

    return Scaffold(
      appBar: AppBar(
        titleSpacing: 0,
        // 개수는 아래 '전체 선택(N개)'·'남은 N개'에 나온다 (좁은 화면에서 제목이 잘려서 뺌)
        title: const Text('정리하기', style: TextStyle(fontSize: 18)),
        actions: [
          IconButton(
            tooltip: _oldestFirst ? '오래된 것부터' : '최근 것부터',
            icon: Icon(_oldestFirst ? Icons.history : Icons.schedule),
            onPressed: () => setState(() => _oldestFirst = !_oldestFirst),
          ),
          Padding(
            padding: const EdgeInsets.only(right: 8),
            child: SegmentedButton<bool>(
              showSelectedIcon: false,
              style: const ButtonStyle(
                visualDensity: VisualDensity.compact,
                padding: WidgetStatePropertyAll(
                    EdgeInsets.symmetric(horizontal: 8)),
                textStyle: WidgetStatePropertyAll(TextStyle(fontSize: 13)),
              ),
              segments: const [
                ButtonSegment(value: false, label: Text('목록')),
                ButtonSegment(value: true, label: Text('한 장씩')),
              ],
              selected: {_cardMode},
              onSelectionChanged: (v) => setState(() {
                _cardMode = v.first;
                _selected.clear();
              }),
            ),
          ),
        ],
        bottom: PreferredSize(
          preferredSize: const Size.fromHeight(44),
          child: SizedBox(
            height: 44,
            child: ListView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 8),
              children: [
                for (final e in SortScope.labels.entries)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 3, vertical: 6),
                    child: ChoiceChip(
                      label: Text(e.value),
                      selected: _scope == e.key,
                      visualDensity: VisualDensity.compact,
                      onSelected: (_) => setState(() {
                        _scope = e.key;
                        _selected.clear();
                        _skipped.clear();
                        _handled.clear();
                      }),
                    ),
                  ),
              ],
            ),
          ),
        ),
      ),
      body: async.isLoading && all.isEmpty
          ? const Center(child: CircularProgressIndicator())
          : items.isEmpty
              ? _empty()
              : _cardMode
                  ? SortCardView(
                      items: items
                          .where((l) =>
                              !_skipped.contains(l.id) && !_handled.contains(l.id))
                          .toList(),
                      total: items.length,
                      skippedCount:
                          items.where((l) => _skipped.contains(l.id)).length,
                      onSkip: (l) => setState(() => _skipped.add(l.id)),
                      onHandled: (l) => setState(() => _handled.add(l.id)),
                      onRestartSkipped: () => setState(_skipped.clear),
                    )
                  : _list(items),
      bottomNavigationBar:
          !_cardMode && _selected.isNotEmpty ? _actionBar(items) : null,
    );
  }

  Widget _empty() => Center(
        child: Padding(
          padding: const EdgeInsets.all(32),
          child: Text(
            _scope == SortScope.unclassified
                ? '🎉 분류 안 된 링크가 없어요'
                : '여기에 해당하는 링크가 없어요',
            style: TextStyle(fontSize: 15, color: Colors.grey[600]),
          ),
        ),
      );

  Widget _list(List<LinkItem> items) {
    final allSel = _selected.length == items.length;
    return Column(children: [
      Material(
        color: const Color(0xFFF6F5FF),
        child: CheckboxListTile(
          dense: true,
          controlAffinity: ListTileControlAffinity.leading,
          value: allSel ? true : (_selected.isEmpty ? false : null),
          tristate: true,
          title: Text(_selected.isEmpty
              ? '전체 선택 (${items.length}개)'
              : '${_selected.length}개 선택됨'),
          onChanged: (_) => setState(() {
            if (allSel) {
              _selected.clear();
            } else {
              _selected.addAll(items.map((l) => l.id));
            }
          }),
        ),
      ),
      Expanded(
        child: ListView.builder(
          itemCount: items.length,
          itemBuilder: (_, i) => _row(items[i]),
        ),
      ),
    ]);
  }

  Widget _row(LinkItem l) {
    final cat = HubCategory.fromId(l.category);
    final sel = _selected.contains(l.id);
    final rec = l.intent == null ? IntentSuggester.suggest(l) : null;
    final thumb = l.displayThumbnail;
    return InkWell(
      onTap: () => setState(() => sel ? _selected.remove(l.id) : _selected.add(l.id)),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(4, 6, 12, 6),
        child: Row(children: [
          Checkbox(
            value: sel,
            onChanged: (_) =>
                setState(() => sel ? _selected.remove(l.id) : _selected.add(l.id)),
          ),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: SizedBox(
              width: 52,
              height: 38,
              child: thumb.isEmpty
                  ? ColoredBox(
                      color: const Color(0xFFF2F2F7),
                      child: Center(child: Text(cat.emoji)))
                  : Image.network(thumb,
                      fit: BoxFit.cover,
                      errorBuilder: (_, _, _) => ColoredBox(
                          color: const Color(0xFFF2F2F7),
                          child: Center(child: Text(cat.emoji)))),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(l.title.isEmpty ? l.url : l.title,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
              const SizedBox(height: 2),
              Text(
                [
                  '${cat.emoji} ${cat.label}',
                  SaveFeedback.ago(l.createdAt),
                  if (l.intent != null) LinkIntent.labels[l.intent]!,
                  if (l.keep) '📌',
                  if (rec != null) '추천 ${LinkIntent.labels[rec]}',
                ].join(' · '),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 11, color: Colors.grey[600]),
              ),
            ]),
          ),
        ]),
      ),
    );
  }

  Widget _actionBar(List<LinkItem> items) {
    final chosen = items.where((l) => _selected.contains(l.id)).toList();
    // 고른 것들의 추천 분류가 모두 같으면 그걸 추천으로 표시
    final recs = chosen.map(IntentSuggester.suggest).toSet();
    final suggested = recs.length == 1 ? recs.first : null;
    return SafeArea(
      child: Container(
        padding: const EdgeInsets.fromLTRB(12, 8, 12, 8),
        decoration: const BoxDecoration(
          color: Colors.white,
          boxShadow: [BoxShadow(color: Color(0x22000000), blurRadius: 8)],
        ),
        child: Row(children: [
          Expanded(
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: () async {
                final intent =
                    await LinkBulkActions.pickIntent(context, suggested: suggested);
                if (intent == null) return;
                await LinkBulkActions.setIntent(ref, chosen, intent);
                _done('${chosen.length}개를 ${LinkIntent.labels[intent]}(으)로 정리했어요');
              },
              child: const Text('🏷️ 분류'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8)),
              onPressed: () async {
                final allKept = chosen.every((l) => l.keep);
                await LinkBulkActions.setKeep(ref, chosen, !allKept);
                _done(allKept
                    ? '${chosen.length}개 보관을 해제했어요'
                    : '${chosen.length}개를 📌 오래 보관했어요');
              },
              child: Text(chosen.every((l) => l.keep) ? '📌 해제' : '📌 보관'),
            ),
          ),
          const SizedBox(width: 8),
          Expanded(
            child: FilledButton.tonal(
              style: FilledButton.styleFrom(
                  padding: const EdgeInsets.symmetric(horizontal: 8),
                  backgroundColor: const Color(0xFFFDECEC),
                  foregroundColor: const Color(0xFFC0392B)),
              onPressed: () async {
                final ok = await LinkBulkActions.confirmAndDelete(context, ref, chosen);
                if (ok) setState(_selected.clear);
              },
              child: const Text('🗑️ 지우기', maxLines: 1, softWrap: false),
            ),
          ),
        ]),
      ),
    );
  }

  void _done(String msg) {
    if (!mounted) return;
    setState(_selected.clear);
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      behavior: SnackBarBehavior.floating,
      duration: const Duration(milliseconds: 1500),
      content: Text(msg),
    ));
  }
}

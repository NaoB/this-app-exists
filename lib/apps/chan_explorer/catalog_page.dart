import 'dart:async';

import 'package:flutter/material.dart';

import 'chan_session.dart';
import 'models.dart';
import 'saved_thread.dart';
import 'thread_page.dart';
import 'widgets.dart';

enum CatalogSort {
  active('Recently active'),
  newest('Newest'),
  images('Most images');

  const CatalogSort(this.label);
  final String label;
}

/// Threads whose title or excerpt contains [query], in [sort] order.
List<ChanThread> arrangeThreads(
  List<ChanThread> threads, {
  required CatalogSort sort,
  String query = '',
}) {
  final needle = query.trim().toLowerCase();
  final result = threads
      .where((t) =>
          needle.isEmpty ||
          t.title.toLowerCase().contains(needle) ||
          t.excerpt.toLowerCase().contains(needle))
      .toList();
  switch (sort) {
    case CatalogSort.active:
      break; // Already 4chan's order.
    case CatalogSort.newest:
      result.sort((a, b) => b.no.compareTo(a.no));
    case CatalogSort.images:
      result.sort((a, b) => b.imageCount.compareTo(a.imageCount));
  }
  return result;
}

/// All the threads of a board, saved ones first.
class CatalogPage extends StatefulWidget {
  const CatalogPage({
    super.key,
    required this.session,
    required this.board,
    this.title,
  });

  final ChanSession session;
  final String board;
  final String? title;

  @override
  State<CatalogPage> createState() => _CatalogPageState();
}

class _CatalogPageState extends State<CatalogPage> {
  final _search = TextEditingController();
  List<ChanThread>? _threads;
  Object? _error;
  CatalogSort _sort = CatalogSort.active;

  ChanSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    if (_error != null) setState(() => _error = null);
    try {
      final threads = await _session.api.catalog(widget.board);
      if (mounted) setState(() => _threads = threads);
      await _session.init();
      unawaited(_session.syncBoard(widget.board, threads));
    } catch (e) {
      if (!mounted) return;
      if (_threads == null) {
        setState(() => _error = e);
      } else {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(loadErrorText(e, notFound: 'Board not found.'))),
        );
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final title = widget.title;
    return Scaffold(
      appBar: AppBar(
        title: Text(
            title == null ? '/${widget.board}/' : '/${widget.board}/ $title'),
        actions: [
          PopupMenuButton<CatalogSort>(
            tooltip: 'Sort',
            icon: const Icon(Icons.sort),
            initialValue: _sort,
            onSelected: (sort) => setState(() => _sort = sort),
            itemBuilder: (_) => [
              for (final sort in CatalogSort.values)
                PopupMenuItem(value: sort, child: Text(sort.label)),
            ],
          ),
        ],
      ),
      body: RefreshIndicator(
        onRefresh: _load,
        child: ListenableBuilder(
          listenable: Listenable.merge([_session, _search]),
          builder: (context, _) => _content(context),
        ),
      ),
    );
  }

  Widget _content(BuildContext context) {
    final query = _search.text;
    final savedHere = [
      for (final SavedThread t in _session.saved)
        if (t.info.board == widget.board) t.info,
    ];
    final savedKeys = {for (final t in savedHere) t.key};
    final saved =
        arrangeThreads(savedHere, sort: CatalogSort.active, query: query);
    final threads = arrangeThreads(
      [
        for (final t in _threads ?? const <ChanThread>[])
          if (!savedKeys.contains(t.key)) t,
      ],
      sort: _sort,
      query: query,
    );
    return CustomScrollView(
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      slivers: [
        SliverToBoxAdapter(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 4, 12, 12),
            child: TextField(
              controller: _search,
              decoration: InputDecoration(
                hintText: 'Search this board',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(
                  borderRadius: BorderRadius.all(Radius.circular(28)),
                ),
                suffixIcon: query.isEmpty
                    ? null
                    : IconButton(
                        tooltip: 'Clear',
                        icon: const Icon(Icons.close),
                        onPressed: _search.clear,
                      ),
              ),
            ),
          ),
        ),
        if (saved.isNotEmpty) ...[
          _label(context, 'Saved'),
          _grid(context, saved),
          if (threads.isNotEmpty) _label(context, 'On 4chan now'),
        ],
        if (_threads == null)
          SliverFillRemaining(
            hasScrollBody: false,
            child: _error == null
                ? const Center(child: CircularProgressIndicator())
                : ChanMessage(
                    icon: Icons.cloud_off,
                    text: loadErrorText(_error!,
                        notFound: 'There is no board called '
                            '/${widget.board}/.'),
                    onRetry: _load,
                  ),
          )
        else if (threads.isEmpty && saved.isEmpty)
          SliverFillRemaining(
            hasScrollBody: false,
            child: ChanMessage(
              icon: Icons.search_off,
              text: query.isEmpty
                  ? 'This board has no threads.'
                  : 'No thread matches "$query".',
            ),
          )
        else
          _grid(context, threads),
        SliverPadding(
          padding:
              EdgeInsets.only(bottom: 16 + MediaQuery.paddingOf(context).bottom),
        ),
      ],
    );
  }

  Widget _label(BuildContext context, String text) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        sliver: SliverToBoxAdapter(
          child: Text(text, style: Theme.of(context).textTheme.titleMedium),
        ),
      );

  Widget _grid(BuildContext context, List<ChanThread> threads) => SliverPadding(
        padding: const EdgeInsets.fromLTRB(12, 0, 12, 8),
        sliver: SliverGrid.builder(
          gridDelegate: SliverGridDelegateWithMaxCrossAxisExtent(
            maxCrossAxisExtent: 260,
            mainAxisExtent: ThreadCard.height(context),
            crossAxisSpacing: 10,
            mainAxisSpacing: 10,
          ),
          itemCount: threads.length,
          itemBuilder: (context, i) => ThreadCard(
            key: ValueKey(threads[i].key),
            session: _session,
            thread: threads[i],
            onTap: () => openThread(context, _session, threads[i]),
          ),
        ),
      );
}

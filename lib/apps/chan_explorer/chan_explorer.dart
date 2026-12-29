import 'package:flutter/material.dart';

import '../../harness/mini_app.dart';
import 'catalog_page.dart';
import 'chan_session.dart';
import 'models.dart';
import 'thread_page.dart';
import 'widgets.dart';

/// Shared by all the pages, so downloads outlive them.
final chanSession = ChanSession.phone();

final chanExplorerApp = MiniApp(
  id: ChanSession.appId,
  title: 'Chan Explorer',
  description: 'Browse, save and download 4chan pictures',
  icon: Icons.photo_library_outlined,
  builder: (context) => BoardsPage(session: chanSession),
);

/// First page: saved threads, then a board to type or pick.
class BoardsPage extends StatefulWidget {
  const BoardsPage({super.key, required this.session});

  final ChanSession session;

  @override
  State<BoardsPage> createState() => _BoardsPageState();
}

class _BoardsPageState extends State<BoardsPage> {
  final _input = TextEditingController();
  List<ChanBoard>? _boards;
  Object? _error;

  ChanSession get _session => widget.session;

  @override
  void initState() {
    super.initState();
    _session.init();
    _load();
  }

  @override
  void dispose() {
    _input.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() => _error = null);
    try {
      final boards = await _session.api.boards();
      if (mounted) setState(() => _boards = boards);
    } catch (e) {
      if (mounted) setState(() => _error = e);
    }
  }

  void _open(String board) {
    FocusScope.of(context).unfocus();
    final known = _boards?.where((b) => b.id == board).firstOrNull;
    Navigator.of(context).push(MaterialPageRoute<void>(
      builder: (_) => CatalogPage(
        session: _session,
        board: board,
        title: known?.title,
      ),
    ));
  }

  void _openTyped() {
    final board = normalizeBoard(_input.text);
    if (board != null) {
      _open(board);
    } else if (_input.text.trim().isNotEmpty) {
      ScaffoldMessenger.of(context)
        ..hideCurrentSnackBar()
        ..showSnackBar(const SnackBar(
          content: Text('Type a short board name, such as wg'),
        ));
    }
  }

  /// Boards matching what is typed: by name first, then by title.
  List<ChanBoard> _matches() {
    final query = _input.text.trim().toLowerCase().replaceAll('/', '');
    final visible = (_boards ?? const <ChanBoard>[])
        .where((b) => b.worksafe || _session.showAdult);
    if (query.isEmpty) return visible.toList();
    return [
      ...visible.where((b) => b.id.startsWith(query)),
      ...visible.where((b) =>
          !b.id.startsWith(query) && b.title.toLowerCase().contains(query)),
    ];
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Chan Explorer')),
      body: ListenableBuilder(
        listenable: Listenable.merge([_session, _input]),
        builder: (context, _) {
          final saved = _session.saved;
          final boards = _matches();
          return CustomScrollView(
            keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
            slivers: [
              SliverToBoxAdapter(child: _inputField()),
              if (saved.isNotEmpty && _input.text.isEmpty) ...[
                _header(context, 'Saved threads',
                    '${saved.length} · ${formatBytes(_session.savedBytes)}'),
                SliverToBoxAdapter(
                  child: SizedBox(
                    height: ThreadCard.height(context),
                    child: ListView.separated(
                      scrollDirection: Axis.horizontal,
                      padding: const EdgeInsets.symmetric(horizontal: 16),
                      itemCount: saved.length,
                      separatorBuilder: (_, __) => const SizedBox(width: 12),
                      itemBuilder: (context, i) => SizedBox(
                        width: ThreadCard.width,
                        child: ThreadCard(
                          session: _session,
                          thread: saved[i].info,
                          showBoard: true,
                          onTap: () =>
                              openThread(context, _session, saved[i].info),
                        ),
                      ),
                    ),
                  ),
                ),
              ],
              _header(context, 'Boards', null),
              SliverToBoxAdapter(
                child: SwitchListTile(
                  title: const Text('Show adult boards'),
                  value: _session.showAdult,
                  onChanged: _session.setShowAdult,
                ),
              ),
              if (_boards == null)
                SliverToBoxAdapter(
                  child: _error == null
                      ? const Padding(
                          padding: EdgeInsets.all(48),
                          child: Center(child: CircularProgressIndicator()),
                        )
                      : ChanMessage(
                          icon: Icons.cloud_off,
                          text: loadErrorText(_error!,
                              notFound: 'The list of boards is unavailable.'),
                          onRetry: _load,
                        ),
                )
              else if (boards.isEmpty)
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.all(24),
                    child: Text(
                      'No listed board matches. '
                      'Tap the arrow to open it by name anyway.',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.bodyMedium,
                    ),
                  ),
                )
              else
                SliverList.builder(
                  itemCount: boards.length,
                  itemBuilder: (context, i) => _BoardTile(
                    board: boards[i],
                    onTap: () => _open(boards[i].id),
                  ),
                ),
              SliverPadding(
                padding: EdgeInsets.only(
                    bottom: 16 + MediaQuery.paddingOf(context).bottom),
              ),
            ],
          );
        },
      ),
    );
  }

  Widget _inputField() => Padding(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
        child: TextField(
          controller: _input,
          autocorrect: false,
          textInputAction: TextInputAction.go,
          onSubmitted: (_) => _openTyped(),
          decoration: InputDecoration(
            hintText: 'Board name, such as wg',
            prefixIcon: const Icon(Icons.search),
            border: const OutlineInputBorder(
              borderRadius: BorderRadius.all(Radius.circular(28)),
            ),
            suffixIcon: IconButton(
              tooltip: 'Open board',
              icon: const Icon(Icons.arrow_forward),
              onPressed: _openTyped,
            ),
          ),
        ),
      );

  Widget _header(BuildContext context, String title, String? detail) {
    final theme = Theme.of(context);
    return SliverToBoxAdapter(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
        child: Row(
          children: [
            Expanded(child: Text(title, style: theme.textTheme.titleMedium)),
            if (detail != null)
              Text(detail,
                  style: theme.textTheme.bodySmall
                      ?.copyWith(color: theme.colorScheme.onSurfaceVariant)),
          ],
        ),
      ),
    );
  }
}

class _BoardTile extends StatelessWidget {
  const _BoardTile({required this.board, required this.onTap});

  final ChanBoard board;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final colors = Theme.of(context).colorScheme;
    return ListTile(
      leading: Container(
        width: 64,
        padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 4),
        decoration: BoxDecoration(
          color: colors.primaryContainer,
          borderRadius: BorderRadius.circular(10),
        ),
        child: FittedBox(
          fit: BoxFit.scaleDown,
          child: Text(
            '/${board.id}/',
            style: TextStyle(
              color: colors.onPrimaryContainer,
              fontWeight: FontWeight.w700,
            ),
          ),
        ),
      ),
      title: Text(board.title),
      trailing: board.worksafe
          ? null
          : Text('18+', style: TextStyle(color: colors.error)),
      onTap: onTap,
    );
  }
}

import 'package:material_ui/material_ui.dart';

import '../../app/brand.dart';
import 'operations.dart';

class DirectoryPage<T> extends StatefulWidget {
  const DirectoryPage({
    super.key,
    required this.title,
    required this.load,
    required this.item,
    this.add,
    this.addLabel,
    this.showSearch = true,
    this.sourceHeader,
    this.leading,
  });

  final String title;
  final Future<List<T>> Function(int offset, String search) load;
  final Widget Function(
    BuildContext context,
    T value,
    Future<void> Function(Future<void> Function()) act,
  )
  item;
  final Future<void> Function(BuildContext context)? add;
  final String? addLabel;
  final bool showSearch;
  final Widget Function(int revision)? sourceHeader;
  final Widget? leading;

  @override
  State<DirectoryPage<T>> createState() => _DirectoryPageState<T>();
}

class _DirectoryPageState<T> extends State<DirectoryPage<T>> {
  final _search = TextEditingController();
  final List<T> _items = [];
  String _term = '';
  String? _error;
  int _revision = 0;
  bool _loading = true;
  bool _mutating = false;
  bool _more = false;

  @override
  void initState() {
    super.initState();
    _reload();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _reload({bool append = false}) async {
    if (append && _loading) return;
    final revision = ++_revision;
    final offset = append ? _items.length : 0;
    setState(() {
      _error = null;
      _loading = true;
      if (!append) _items.clear();
    });
    try {
      final next = await widget.load(offset, _term);
      if (!mounted || revision != _revision) return;
      setState(() {
        _items.addAll(next);
        _more = next.length == operationsPageSize;
      });
    } catch (error) {
      if (mounted && revision == _revision) {
        setState(
          () => _error = error is OperationsIssue
              ? error.message
              : 'Daftar belum dapat dimuat.',
        );
      }
    } finally {
      if (mounted && revision == _revision) setState(() => _loading = false);
    }
  }

  Future<void> _act(Future<void> Function() action) async {
    if (_mutating) return;
    setState(() => _mutating = true);
    String? issue;
    try {
      await action();
    } catch (error) {
      issue = error is OperationsIssue
          ? error.message
          : 'Hasil belum dapat dikonfirmasi. Periksa data terbaru.';
    } finally {
      if (mounted) {
        await _reload();
        if (mounted) {
          setState(() => _mutating = false);
          if (issue != null) {
            showHalaqahNotice(context, issue, tone: HalaqahNoticeTone.error);
          }
        }
      }
    }
  }

  void _submitSearch(String value) {
    _term = value.trim();
    _reload();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      leading: widget.leading,
      title: Text(widget.title),
      actions: [
        IconButton(
          onPressed: _mutating ? null : _reload,
          tooltip: 'Muat ulang',
          icon: const Icon(Icons.refresh),
        ),
        if (widget.add case final add? when widget.addLabel == null)
          IconButton(
            onPressed: _mutating ? null : () => _act(() => add(context)),
            tooltip: 'Tambah',
            icon: const Icon(Icons.add),
          ),
      ],
    ),
    body: SafeArea(
      child: Column(
        children: [
          if (widget.add case final add? when widget.addLabel != null)
            Align(
              alignment: Alignment.centerRight,
              child: Padding(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 4),
                child: FilledButton.icon(
                  onPressed: _mutating ? null : () => _act(() => add(context)),
                  icon: const Icon(Icons.add),
                  label: Text(widget.addLabel!),
                ),
              ),
            ),
          if (widget.showSearch)
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
              child: TextField(
                controller: _search,
                onSubmitted: _submitSearch,
                textInputAction: TextInputAction.search,
                decoration: InputDecoration(
                  labelText: 'Cari nama',
                  suffixIcon: IconButton(
                    tooltip: 'Cari',
                    icon: const Icon(Icons.search),
                    onPressed: () => _submitSearch(_search.text),
                  ),
                ),
              ),
            ),
          if (_loading || _mutating) const LinearProgressIndicator(),
          Expanded(
            child: RefreshIndicator(
              onRefresh: () async {
                if (!_mutating) await _reload();
              },
              child: ListView.builder(
                padding: const EdgeInsets.symmetric(
                  horizontal: 16,
                  vertical: 8,
                ),
                physics: const AlwaysScrollableScrollPhysics(),
                itemCount: _items.length + 2,
                itemBuilder: (context, index) {
                  if (index == 0) {
                    return widget.sourceHeader?.call(_revision) ??
                        const SizedBox.shrink();
                  }
                  if (index <= _items.length) {
                    return IgnorePointer(
                      ignoring: _mutating,
                      child: widget.item(context, _items[index - 1], _act),
                    );
                  }
                  if (_loading) return const SizedBox.shrink();
                  if (_error case final error?) {
                    return ListTile(
                      title: Text(error),
                      trailing: TextButton(
                        onPressed: _reload,
                        child: const Text('Coba lagi'),
                      ),
                    );
                  }
                  if (_items.isEmpty) return const Text('Belum ada data.');
                  return _more
                      ? TextButton(
                          onPressed: () => _reload(append: true),
                          child: const Text('Muat berikutnya'),
                        )
                      : const SizedBox.shrink();
                },
              ),
            ),
          ),
        ],
      ),
    ),
  );
}

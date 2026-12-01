import 'package:material_ui/material_ui.dart';
import 'package:uuid/uuid.dart';

import '../../core/auth/session.dart';
import '../operations/directory_page.dart';
import 'study.dart';

const _fields = 'id,tanggal,materi,isi_catatan,lokasi,pemateri,tags,updated_at';

List<String> noteTags(String text) => text
    .split(',')
    .map((tag) => tag.trim())
    .where((tag) => tag.isNotEmpty)
    .toSet()
    .toList();

class NotesPage extends StatelessWidget {
  const NotesPage(this.backend, this.scope, {super.key});
  final StudyBackend backend;
  final Profile scope;

  Future<List<Map<String, dynamic>>> _load(int offset, String search) async {
    backend.member(scope);
    await backend.check(scope);
    var query = backend.client
        .from('notes')
        .select(_fields)
        .eq('user_id', scope.id);
    final term = search.trim();
    if (term.startsWith('#') && term.length > 1) {
      query = query.contains('tags', [term.substring(1).trim()]);
    } else if (parseDay(term) != null) {
      query = query.eq('tanggal', term);
    } else if (term.isNotEmpty) {
      final escaped = term
          .replaceAll(r'\', r'\\')
          .replaceAll('"', r'\"')
          .replaceAll('%', r'\%')
          .replaceAll('_', r'\_')
          .replaceAll('*', r'\%');
      query = query.or(
        'materi.ilike."%$escaped%",isi_catatan.ilike."%$escaped%",lokasi.ilike."%$escaped%"',
      );
    }
    return query
        .order('tanggal', ascending: false)
        .order('id')
        .range(offset, offset + 24);
  }

  Future<void> _edit(BuildContext context, Map<String, dynamic>? note) async {
    await Navigator.push(
      context,
      MaterialPageRoute(builder: (_) => _NoteEditor(backend, scope, note)),
    );
  }

  @override
  Widget build(BuildContext context) => DirectoryPage<Map<String, dynamic>>(
    leading: studyBack(context, scope),
    title: 'Catatan Saya',
    load: _load,
    sourceHeader: (_) => const Padding(
      padding: EdgeInsets.all(12),
      child: Text(
        'Cari isi, materi atau lokasi. Gunakan #tag atau tanggal YYYY-MM-DD.',
      ),
    ),
    add: (context) => _edit(context, null),
    item: (context, row, act) => ListTile(
      title: Text((row['materi'] as String?) ?? 'Catatan'),
      subtitle: Text(row['tanggal'] as String),
      trailing: const Icon(Icons.chevron_right),
      onTap: () => act(() => _edit(context, row)),
    ),
  );
}

class _NoteEditor extends StatefulWidget {
  const _NoteEditor(this.backend, this.scope, this.original);
  final StudyBackend backend;
  final Profile scope;
  final Map<String, dynamic>? original;
  @override
  State<_NoteEditor> createState() => _NoteEditorState();
}

class _NoteEditorState extends State<_NoteEditor> {
  late final String _id =
      widget.original?['id'] as String? ?? const Uuid().v4();
  late final Map<String, String> _draft = {
    'tanggal': widget.original?['tanggal'] as String? ?? dayKey(DateTime.now()),
    for (final key in ['materi', 'isi_catatan', 'lokasi', 'pemateri'])
      key: widget.original?[key] as String? ?? '',
    'tags': (widget.original?['tags'] as List?)?.join(', ') ?? '',
  };
  bool _busy = false;
  String? _error;
  bool _attemptedInsert = false;

  Future<void> _save() async {
    if (parseDay(_draft['tanggal']!) == null ||
        _draft['materi']!.trim().isEmpty ||
        _draft['isi_catatan']!.trim().isEmpty) {
      setState(() => _error = 'Tanggal valid, materi dan isi wajib diisi.');
      return;
    }
    await _perform(() async {
      final payload = {
        ..._draft,
        'materi': _draft['materi']!.trim(),
        'tags': noteTags(_draft['tags']!),
      };
      final table = widget.backend.client.from('notes');
      final original = widget.original;
      if (original == null) {
        if (_attemptedInsert) {
          final row = await table
              .select(_fields)
              .eq('id', _id)
              .eq('user_id', widget.scope.id)
              .maybeSingle();
          if (row != null) {
            if (payload.entries.every(
              (entry) => entry.key == 'tags'
                  ? (row['tags'] as List?)?.join(',') ==
                        (entry.value as List).join(',')
                  : row[entry.key] == entry.value,
            )) {
              return;
            }
            throw const SessionIssue(
              'Simpanan sebelumnya ditemukan. Buka catatan dari daftar sebelum mengubahnya.',
            );
          }
        }
        _attemptedInsert = true;
        await table
            .insert({...payload, 'id': _id, 'user_id': widget.scope.id})
            .select('id')
            .single();
      } else {
        final row = await table
            .update(payload)
            .eq('id', _id)
            .eq('user_id', widget.scope.id)
            .eq('updated_at', original['updated_at'] as String)
            .select('id')
            .maybeSingle();
        if (row == null) {
          throw const SessionIssue(
            'Catatan berubah. Buka ulang untuk melihat salinan terbaru.',
          );
        }
      }
    });
  }

  Future<void> _perform(Future<void> Function() action) async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      widget.backend.member(widget.scope);
      await widget.backend.check(widget.scope);
      await action();
      if (mounted) Navigator.pop(context);
    } catch (error) {
      if (mounted) setState(() => _error = studyError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _delete() async {
    final confirmed = await showDialog<bool>(
      useRootNavigator: false,
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Hapus catatan?'),
        content: const Text('Isi catatan akan dihapus dari akun.'),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Hapus'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _perform(() async {
      final row = await widget.backend.client
          .from('notes')
          .delete()
          .eq('id', _id)
          .eq('user_id', widget.scope.id)
          .eq('updated_at', widget.original!['updated_at'] as String)
          .select('id')
          .maybeSingle();
      if (row == null) {
        throw const SessionIssue('Catatan sudah berubah atau tidak tersedia.');
      }
    });
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(
      title: Text(widget.original == null ? 'Catatan baru' : 'Detail catatan'),
      actions: [
        if (widget.original != null)
          IconButton(
            onPressed: _busy ? null : _delete,
            icon: const Icon(Icons.delete_outline),
            tooltip: 'Hapus catatan',
          ),
      ],
    ),
    body: ListView(
      padding: const EdgeInsets.all(16),
      children: [
        for (final field in const [
          ('tanggal', 'Tanggal (YYYY-MM-DD)'),
          ('materi', 'Materi'),
          ('pemateri', 'Pemateri'),
          ('lokasi', 'Lokasi'),
          ('tags', 'Tag, pisahkan dengan koma'),
          ('isi_catatan', 'Isi catatan'),
        ])
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: TextFormField(
              enabled: !_busy,
              initialValue: _draft[field.$1],
              decoration: InputDecoration(labelText: field.$2),
              maxLines: field.$1 == 'isi_catatan' ? 8 : 1,
              onChanged: (value) => _draft[field.$1] = value,
            ),
          ),
        if (_error != null) Text(_error!),
        FilledButton(
          onPressed: _busy ? null : _save,
          child: Text(_busy ? 'Menyimpan…' : 'Simpan'),
        ),
      ],
    ),
  );
}

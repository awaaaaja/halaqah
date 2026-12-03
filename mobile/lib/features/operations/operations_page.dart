import 'package:material_ui/material_ui.dart';
import 'package:go_router/go_router.dart';

import '../../core/auth/session.dart';
import '../../app/brand.dart';
import '../attendance/attendance.dart';
import '../attendance/meeting_page.dart';
import 'directory_page.dart';
import 'operations.dart';

class OperationsMenu extends StatelessWidget {
  const OperationsMenu({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Operasional')),
    body: SafeArea(
      child: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          for (final (path, icon, label) in const [
            ('akun', Icons.manage_accounts_outlined, 'Kelola Akun'),
            ('approval', Icons.fact_check_outlined, 'Approval Anggota'),
            ('kelompok', Icons.groups_outlined, 'Kelola Kelompok'),
            ('murabbi', Icons.school_outlined, 'Murabbi'),
          ])
            ListTile(
              leading: Icon(icon),
              title: Text(label),
              trailing: const Icon(Icons.chevron_right),
              onTap: () => context.push('/pengelola/$path'),
            ),
        ],
      ),
    ),
  );
}

class RosterPage extends StatelessWidget {
  const RosterPage({
    super.key,
    required this.roster,
    required this.repository,
    required this.profile,
  });

  final Roster roster;
  final OperationsRepository repository;
  final Profile profile;

  @override
  Widget build(BuildContext context) {
    if (roster.caller == Role.mentor && profile.groupId == null) {
      return Scaffold(
        appBar: AppBar(title: Text(roster.label)),
        body: const Center(
          child: Text('Belum ada kelompok. Hubungi Super Admin.'),
        ),
      );
    }
    return DirectoryPage<Person>(
      title: roster.label,
      addLabel: roster == Roster.accounts ? 'Buat Akun' : null,
      load: (offset, term) =>
          repository.people(roster, offset: offset, search: term),
      sourceHeader: (_) => Column(
        children: [
          if (roster == Roster.members)
            ListTile(
              leading: const Icon(Icons.person_add_outlined),
              title: const Text('Tambah anggota'),
              onTap: () => context.push('/mentor/kandidat'),
            ),
          if (roster != Roster.members && !repository.writesEnabled)
            const _ReadOnly(),
        ],
      ),
      add: roster == Roster.accounts && repository.writesEnabled
          ? (context) async {
              final form = await showDialog<NewAccount>(
                context: context,
                builder: (_) =>
                    _AccountDialog<NewAccount>(repository: repository),
              );
              if (form != null) {
                await repository.createAccount(form);
                if (context.mounted) {
                  showHalaqahNotice(context, 'Akun berhasil dibuat.');
                }
              }
            }
          : null,
      item: (context, person, act) => ListTile(
        title: Text(person.name),
        subtitle: Text(
          [
            person.nim,
            person.email,
            person.groupName,
            if (roster != Roster.members) person.role.label,
            if (roster != Roster.members) accountStatusLabel(person.status),
          ].nonNulls.join(' · '),
        ),
        trailing: !repository.writesEnabled
            ? null
            : switch (roster) {
                Roster.candidates => TextButton(
                  onPressed: () => act(() => repository.assign(person.id)),
                  child: const Text('Tambahkan'),
                ),
                Roster.approval => PopupMenuButton<bool>(
                  tooltip: 'Tinjau pengajuan',
                  onSelected: (approved) => act(() async {
                    if (await _confirm(
                      context,
                      approved ? 'Setujui akun?' : 'Tolak akun?',
                      person.name,
                    )) {
                      await repository.approve(person.id, approved);
                    }
                  }),
                  itemBuilder: (_) => const [
                    PopupMenuItem(value: true, child: Text('Setujui')),
                    PopupMenuItem(value: false, child: Text('Tolak')),
                  ],
                ),
                Roster.accounts || Roster.mentors => IconButton(
                  tooltip: 'Edit akun',
                  icon: const Icon(Icons.edit_outlined),
                  onPressed: () => act(() async {
                    final form = await showDialog<AccountChange>(
                      context: context,
                      builder: (_) => _AccountDialog<AccountChange>(
                        repository: repository,
                        person: person,
                      ),
                    );
                    if (form != null) {
                      await repository.editAccount(person, form);
                    }
                  }),
                ),
                _ => null,
              },
      ),
    );
  }
}

class GroupsPage extends StatelessWidget {
  const GroupsPage({super.key, required this.repository});
  final OperationsRepository repository;

  Future<void> _form(BuildContext context, Group? group) async {
    final values = await showDialog<({String name, String? description})>(
      context: context,
      builder: (_) => _GroupDialog(group: group),
    );
    if (values != null) {
      await repository.saveGroup(group, values.name, values.description);
    }
  }

  @override
  Widget build(BuildContext context) => DirectoryPage<Group>(
    title: 'Kelola Kelompok',
    sourceHeader: (_) =>
        repository.writesEnabled ? const SizedBox.shrink() : const _ReadOnly(),
    load: (offset, term) => repository.groups(offset: offset, search: term),
    add: repository.writesEnabled ? (context) => _form(context, null) : null,
    item: (context, group, act) => ListTile(
      title: Text(group.name),
      subtitle: Text(
        [
          group.mentorName ??
              (group.mentorId == null
                  ? 'Belum memiliki Murabbi'
                  : 'Murabbi ditugaskan'),
          group.description,
        ].nonNulls.join(' · '),
      ),
      trailing: !repository.writesEnabled
          ? null
          : PopupMenuButton<String>(
              tooltip: 'Aksi kelompok',
              onSelected: (action) => act(() async {
                switch (action) {
                  case 'edit':
                    await _form(context, group);
                  case 'mentor':
                    final mentor = await _picker<Person>(
                      context,
                      'Pilih Murabbi',
                      (offset, search) => repository.people(
                        Roster.mentors,
                        offset: offset,
                        search: search,
                      ),
                      (person) => person.name,
                      eligible: (person) =>
                          person.status == AccountStatus.active &&
                          (person.groupId == null ||
                              person.groupId == group.id),
                    );
                    if (mentor != null) {
                      await repository.replaceMentor(group, mentor);
                    }
                  case 'detach':
                    if (await _confirm(
                      context,
                      'Lepaskan Murabbi?',
                      group.name,
                    )) {
                      await repository.replaceMentor(group, null);
                    }
                  case 'delete':
                    if (await _confirm(
                      context,
                      'Hapus kelompok?',
                      group.name,
                    )) {
                      await repository.deleteGroup(group);
                    }
                }
              }),
              itemBuilder: (_) => [
                const PopupMenuItem(
                  value: 'edit',
                  child: Text('Edit kelompok'),
                ),
                const PopupMenuItem(
                  value: 'mentor',
                  child: Text('Tetapkan Murabbi'),
                ),
                if (group.mentorId != null)
                  const PopupMenuItem(
                    value: 'detach',
                    child: Text('Lepaskan Murabbi'),
                  ),
                const PopupMenuItem(
                  value: 'delete',
                  child: Text('Hapus kelompok'),
                ),
              ],
            ),
    ),
  );
}

class DashboardPage extends StatelessWidget {
  const DashboardPage({super.key, required this.repository, this.attendance});
  final OperationsRepository repository;
  final AttendanceRepository? attendance;

  @override
  Widget build(BuildContext context) => DirectoryPage<LiveSession>(
    title: 'Ringkasan',
    showSearch: false,
    load: (offset, _) => repository.openSessions(offset),
    sourceHeader: (revision) => Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        FilledButton.icon(
          onPressed: () => context.push('/pengelola/operasional'),
          icon: const Icon(Icons.settings_outlined),
          label: const Text('Buka operasional'),
        ),
        _OverviewPane(key: ValueKey(revision), repository: repository),
        const SizedBox(height: 16),
        Text('Sesi aktif', style: Theme.of(context).textTheme.titleLarge),
      ],
    ),
    item: (context, session, _) => ListTile(
      title: Text(session.title.isEmpty ? 'Liqa' : session.title),
      subtitle: Text([session.groupName, session.date].nonNulls.join(' · ')),
      trailing: attendance == null ? null : const Icon(Icons.chevron_right),
      onTap: attendance == null
          ? null
          : () {
              final records = attendance!.checkIns(session.id);
              showModalBottomSheet<void>(
                context: context,
                showDragHandle: true,
                builder: (context) => SafeArea(
                  child: FutureBuilder(
                    future: records,
                    builder: (context, snapshot) {
                      if (snapshot.connectionState != ConnectionState.done) {
                        return const Center(child: CircularProgressIndicator());
                      }
                      if (snapshot.hasError) {
                        return const Center(
                          child: Text('Kehadiran belum dapat dimuat.'),
                        );
                      }
                      final entries = snapshot.data ?? [];
                      return ListView.builder(
                        padding: const EdgeInsets.all(16),
                        itemCount: entries.isEmpty ? 1 : entries.length,
                        itemBuilder: (_, index) => entries.isEmpty
                            ? const Text('Belum ada kehadiran.')
                            : CheckInTile(entry: entries[index]),
                      );
                    },
                  ),
                ),
              );
            },
    ),
  );
}

class _OverviewPane extends StatefulWidget {
  const _OverviewPane({super.key, required this.repository});
  final OperationsRepository repository;
  @override
  State<_OverviewPane> createState() => _OverviewPaneState();
}

class _OverviewPaneState extends State<_OverviewPane> {
  late final Future<Overview> _summary = widget.repository.overview();

  @override
  Widget build(BuildContext context) => FutureBuilder(
    future: _summary,
    builder: (context, snapshot) {
      if (snapshot.connectionState != ConnectionState.done) {
        return const LinearProgressIndicator();
      }
      final value = snapshot.data;
      if (value == null) return const Text('Ringkasan belum tersedia.');
      return Wrap(
        spacing: 8,
        runSpacing: 4,
        children: [
          for (final (amount, label) in [
            (value.groups, 'kelompok'),
            (value.members, 'anggota aktif'),
            (value.mentors, 'Murabbi aktif'),
            (value.pending, 'menunggu approval'),
            (value.openSessions, 'sesi aktif'),
          ])
            Chip(label: Text('$amount $label')),
        ],
      );
    },
  );
}

class _ReadOnly extends StatelessWidget {
  const _ReadOnly();
  @override
  Widget build(BuildContext context) => const ListTile(
    leading: Icon(Icons.lock_outline),
    title: Text('Perubahan belum diaktifkan di lingkungan ini.'),
  );
}

Future<bool> _confirm(
  BuildContext context,
  String title,
  String detail,
) async =>
    await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: Text(title),
        content: Text(detail),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Batal'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Konfirmasi'),
          ),
        ],
      ),
    ) ??
    false;

Future<T?> _picker<T>(
  BuildContext context,
  String title,
  Future<List<T>> Function(int, String) load,
  String Function(T) label, {
  bool Function(T)? eligible,
}) => showModalBottomSheet<T>(
  context: context,
  isScrollControlled: true,
  useSafeArea: true,
  builder: (context) => FractionallySizedBox(
    heightFactor: .8,
    child: DirectoryPage<T>(
      title: title,
      load: load,
      item: (context, record, _) => ListTile(
        title: Text(label(record)),
        enabled: eligible?.call(record) ?? true,
        onTap: () => Navigator.pop(context, record),
      ),
    ),
  ),
);

class _GroupDialog extends StatefulWidget {
  const _GroupDialog({this.group});
  final Group? group;
  @override
  State<_GroupDialog> createState() => _GroupDialogState();
}

class _GroupDialogState extends State<_GroupDialog> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.group?.name);
  late final _description = TextEditingController(
    text: widget.group?.description,
  );

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.group == null ? 'Kelompok baru' : 'Edit kelompok'),
    scrollable: true,
    content: Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          TextFormField(
            controller: _name,
            validator: _required,
            maxLength: 100,
            decoration: const InputDecoration(labelText: 'Nama kelompok'),
          ),
          TextFormField(
            controller: _description,
            maxLength: 250,
            decoration: const InputDecoration(labelText: 'Deskripsi'),
          ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (_key.currentState!.validate()) {
            Navigator.pop(context, (
              name: _name.text.trim(),
              description: _optional(_description.text),
            ));
          }
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}

class _AccountDialog<T> extends StatefulWidget {
  const _AccountDialog({required this.repository, this.person});
  final OperationsRepository repository;
  final Person? person;
  @override
  State<_AccountDialog<T>> createState() => _AccountDialogState<T>();
}

class _AccountDialogState<T> extends State<_AccountDialog<T>> {
  final _key = GlobalKey<FormState>();
  late final _name = TextEditingController(text: widget.person?.name);
  late final _nim = TextEditingController(text: widget.person?.nim);
  final _email = TextEditingController();
  final _password = TextEditingController();
  late Role _role = widget.person?.role ?? Role.member;
  late AccountStatus _status = widget.person?.status ?? AccountStatus.active;
  late String? _groupId = widget.person?.groupId;
  late String? _groupLabel = widget.person?.groupName;

  @override
  void dispose() {
    _name.dispose();
    _nim.dispose();
    _email.dispose();
    _password.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => AlertDialog(
    title: Text(widget.person == null ? 'Akun baru' : 'Edit akun'),
    scrollable: true,
    content: Form(
      key: _key,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        spacing: 12,
        children: [
          TextFormField(
            controller: _name,
            validator: _required,
            decoration: const InputDecoration(labelText: 'Nama'),
          ),
          TextFormField(
            controller: _nim,
            decoration: const InputDecoration(labelText: 'NIM'),
          ),
          if (widget.person == null) ...[
            TextFormField(
              controller: _email,
              keyboardType: TextInputType.emailAddress,
              validator: (value) => (value?.trim().contains('@') ?? false)
                  ? null
                  : 'Email tidak valid',
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextFormField(
              controller: _password,
              obscureText: true,
              enableSuggestions: false,
              autocorrect: false,
              validator: (value) =>
                  (value?.length ?? 0) >= 6 ? null : 'Minimal 6 karakter',
              decoration: const InputDecoration(labelText: 'Kata sandi awal'),
            ),
          ],
          DropdownButtonFormField(
            initialValue: _role,
            decoration: const InputDecoration(labelText: 'Role'),
            items: Role.values
                .map(
                  (role) =>
                      DropdownMenuItem(value: role, child: Text(role.label)),
                )
                .toList(),
            onChanged: (role) {
              if (role != null) setState(() => _role = role);
            },
          ),
          if (widget.person != null)
            DropdownButtonFormField(
              initialValue: _status,
              decoration: const InputDecoration(labelText: 'Status'),
              items: AccountStatus.values
                  .map(
                    (value) => DropdownMenuItem(
                      value: value,
                      child: Text(accountStatusLabel(value)),
                    ),
                  )
                  .toList(),
              onChanged: (status) {
                if (status != null) setState(() => _status = status);
              },
            ),
          OutlinedButton(
            onPressed: () async {
              final value = await _picker<Group>(
                context,
                'Pilih kelompok',
                (offset, search) =>
                    widget.repository.groups(offset: offset, search: search),
                (group) => group.name,
              );
              if (mounted && value != null) {
                setState(() {
                  _groupId = value.id;
                  _groupLabel = value.name;
                });
              }
            },
            child: Text(_groupLabel ?? 'Pilih kelompok'),
          ),
          if (_groupId != null)
            TextButton(
              onPressed: () => setState(() {
                _groupId = null;
                _groupLabel = null;
              }),
              child: const Text('Lepaskan kelompok'),
            ),
        ],
      ),
    ),
    actions: [
      TextButton(
        onPressed: () => Navigator.pop(context),
        child: const Text('Batal'),
      ),
      FilledButton(
        onPressed: () {
          if (!_key.currentState!.validate()) return;
          final name = _name.text.trim();
          final nim = _optional(_nim.text);
          if (widget.person == null) {
            Navigator.pop<T>(
              context,
              (
                email: _email.text.trim(),
                password: _password.text,
                name: name,
                nim: nim,
                role: _role,
                groupId: _groupId,
              ) as T,
            );
          } else {
            Navigator.pop<T>(
              context,
              (
                name: name,
                nim: nim,
                role: _role,
                status: _status,
                groupId: _groupId,
              ) as T,
            );
          }
        },
        child: const Text('Simpan'),
      ),
    ],
  );
}

String? _optional(String value) => value.trim().isEmpty ? null : value.trim();
String? _required(String? value) =>
    (value?.trim().isEmpty ?? true) ? 'Wajib diisi.' : null;

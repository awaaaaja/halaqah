import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/auth/session.dart';

const operationsPageSize = 25;

enum Roster {
  members('Anggota Saya'),
  candidates('Tambah Anggota'),
  accounts('Kelola Akun'),
  approval('Approval Anggota'),
  mentors('Murabbi');

  const Roster(this.label);
  final String label;
  Role get caller =>
      this == members || this == candidates ? Role.mentor : Role.operator;
}

typedef Person = ({
  String id,
  String name,
  String? nim,
  String? email,
  Role role,
  AccountStatus status,
  String? groupId,
  String? groupName,
});
typedef Group = ({
  String id,
  String name,
  String? description,
  String? mentorId,
  String? mentorName,
});
typedef LiveSession = ({
  String id,
  String title,
  String date,
  String? groupName,
});
typedef Overview = ({
  int groups,
  int members,
  int mentors,
  int pending,
  int openSessions,
});
typedef NewAccount = ({
  String email,
  String password,
  String name,
  String? nim,
  Role role,
  String? groupId,
});
typedef AccountChange = ({
  String name,
  String? nim,
  Role role,
  AccountStatus status,
  String? groupId,
});

class OperationsIssue implements Exception {
  const OperationsIssue(this.message);
  final String message;
}

abstract interface class OperationsRepository {
  bool get writesEnabled;
  Future<List<Person>> people(
    Roster roster, {
    required int offset,
    String search = '',
  });
  Future<List<Group>> groups({required int offset, String search = ''});
  Future<List<LiveSession>> openSessions(int offset);
  Future<Overview> overview();
  Future<void> assign(String participantId);
  Future<void> approve(String participantId, bool approved);
  Future<void> createAccount(NewAccount account);
  Future<void> editAccount(Person original, AccountChange change);
  Future<void> saveGroup(Group? original, String name, String? description);
  Future<void> replaceMentor(Group group, Person? replacement);
  Future<void> deleteGroup(Group group);
}

final operationsRepositoryProvider = Provider<OperationsRepository?>(
  (_) => null,
);

String accountStatusLabel(AccountStatus status) => switch (status) {
  AccountStatus.active => 'Aktif',
  AccountStatus.pending => 'Menunggu',
  AccountStatus.inactive => 'Nonaktif',
};

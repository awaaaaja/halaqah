import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/features/operations/operations.dart';
import 'package:halaqah_mobile/features/operations/supabase_operations_repository.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

void main() {
  const phase = String.fromEnvironment('OPERATIONS_FIXTURE_PHASE');
  const url = 'http://127.0.0.1:5191';

  Future<SupabaseOperationsRepository> repository(int user) async {
    final client = SupabaseClient(
      url,
      'fixture-key',
      authOptions: const AuthClientOptions(autoRefreshToken: false),
    );
    addTearDown(client.dispose);
    await client.auth.signInWithPassword(
      email: 'fixture-$user@example.invalid',
      password: 'synthetic-only-123',
    );
    return SupabaseOperationsRepository(client, writesEnabled: true);
  }

  test(
    'Flutter claims one candidate atomically and scopes the directory',
    () async {
      final first = await repository(1);
      final peer = await repository(2);
      final candidate = (await first.people(
        Roster.candidates,
        offset: 0,
      )).singleWhere((p) => p.name == 'Kandidat Flutter');
      Future<bool> claim(SupabaseOperationsRepository repo) async {
        try {
          await repo.assign(candidate.id);
          return true;
        } on OperationsIssue {
          return false;
        }
      }

      final claims = await Future.wait([claim(first), claim(peer)]);
      expect(claims.where((success) => success), hasLength(1));
      expect(
        (await first.people(
          Roster.members,
          offset: 0,
        )).any((p) => p.id == candidate.id),
        isTrue,
      );
      expect(
        (await first.people(
          Roster.candidates,
          offset: 0,
        )).any((p) => p.id == candidate.id),
        isFalse,
      );
      await expectLater(
        first.people(Roster.accounts, offset: 0),
        throwsA(isA<OperationsIssue>()),
      );
      final inactive = await repository(6);
      await expectLater(
        inactive.people(Roster.members, offset: 0),
        throwsA(isA<OperationsIssue>()),
      );
      final noGroup = await repository(7);
      expect(await noGroup.people(Roster.candidates, offset: 0), isEmpty);
    },
    skip: phase != 'before_web',
  );

  test(
    'operator swaps and detaches a mentor and deletes an empty group',
    () async {
      final operator = await repository(3);
      final roster = await operator.people(Roster.mentors, offset: 0);
      final replacement = roster.singleWhere(
        (person) => person.name == 'Mentor Pengganti',
      );
      final groups = await operator.groups(offset: 0);
      final rotating = groups.singleWhere(
        (group) => group.name == 'Kelompok Rotasi',
      );
      expect(rotating.mentorId, isNotNull);
      final blocked = roster.singleWhere(
        (person) => person.name == 'Mentor Gagal Fixture',
      );
      await expectLater(
        operator.replaceMentor(rotating, blocked),
        throwsA(
          isA<OperationsIssue>().having(
            (error) => error.message,
            'message',
            contains('Penugasan gagal'),
          ),
        ),
      );
      final restored = (await operator.groups(offset: 0))
          .singleWhere((group) => group.id == rotating.id);
      expect(restored.mentorId, rotating.mentorId);
      await operator.replaceMentor(rotating, replacement);
      final moved = (await operator.groups(offset: 0))
          .singleWhere((group) => group.id == rotating.id);
      expect(moved.mentorId, replacement.id);
      expect(moved.mentorName, replacement.name);
      final updatedRoster = await operator.people(Roster.mentors, offset: 0);
      expect(
        updatedRoster
            .singleWhere((person) => person.name == 'Mentor Lama')
            .groupId,
        isNull,
      );
      await operator.replaceMentor(moved, null);
      final after = await operator.groups(offset: 0);
      expect(
        after.singleWhere((group) => group.id == rotating.id).mentorId,
        isNull,
      );
      await expectLater(
        operator.deleteGroup(
          after.singleWhere(
            (group) => group.name == 'Kelompok Uji Operasional',
          ),
        ),
        throwsA(isA<OperationsIssue>()),
      );
      await operator.deleteGroup(
        after.singleWhere((group) => group.name == 'Kelompok Kosong'),
      );
      expect(
        (await operator.groups(offset: 0))
            .any((group) => group.name == 'Kelompok Kosong'),
        isFalse,
      );
    },
    skip: phase != 'before_web',
  );

  test('Flutter reads the assignment from web and the same active dashboard session', () async {
    final mentor = await repository(1);
    final operator = await repository(3);
    final members = await mentor.people(Roster.members, offset: 0);
    expect(
      members.map((person) => person.name),
      containsAll(['Kandidat Flutter', 'Kandidat Web']),
    );
    final sessions = await operator.openSessions(0);
    expect(sessions.single.title, 'Sesi Fixture Bersama');
    expect((await operator.overview()).openSessions, 1);
  }, skip: phase != 'after_web');
}

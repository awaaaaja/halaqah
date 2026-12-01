import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/rendering.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:halaqah_mobile/core/auth/session.dart';
import 'package:halaqah_mobile/features/attendance/attendance.dart';
import 'package:halaqah_mobile/features/attendance/meeting_controller.dart';
import 'package:halaqah_mobile/features/attendance/member_qr_page.dart';
import 'package:material_ui/material_ui.dart';
import 'package:qr_flutter/qr_flutter.dart';

const qrFixture = '0123456789abcdef0123456789abcdef';

void main() {
  late _Fixture repository;
  late MeetingController first;

  setUp(() {
    repository = _Fixture();
    first = MeetingController(repository, 'group');
  });

  tearDown(() async {
    first.dispose();
    await repository.events.close();
  });

  test(
    '30 QR confirmations and repeated frames produce one row per participant',
    () async {
      await first.open('Liqa fixture');
      for (var index = 0; index < 30; index++) {
        await Future.wait([
          first.scan('fixture-$index'),
          first.scan('fixture-$index'),
        ]);
        expect(await first.save(AttendanceStatus.hadir), isTrue);
      }
      expect(repository.lookups, 30);
      expect(first.entries, hasLength(30));
      expect(repository.rows, hasLength(30));
    },
  );

  test('two clients reconcile duplicate inserts without overwriting the initial status', () async {
    final second = MeetingController(repository, 'group');
    addTearDown(second.dispose);
    await first.open('Liqa fixture');
    await second.reload();
    await Future.wait([first.scan(qrFixture), second.scan(qrFixture)]);
    final results = await Future.wait([
      first.save(AttendanceStatus.hadir),
      second.save(AttendanceStatus.izin),
    ]);
    expect(results.where((result) => result), hasLength(1));
    expect(repository.rows, hasLength(1));
    final duplicate = results.first ? second : first;
    expect(duplicate.existing, isNotNull);
    expect(duplicate.notice, contains('sudah tercatat'));
    expect(duplicate.canScan, isFalse);
    expect(await duplicate.save(AttendanceStatus.alpa), isTrue);
    expect(repository.rows.values.single.status, AttendanceStatus.alpa);
    await first.reload();
    expect(first.entries.single.status, AttendanceStatus.alpa);
  });

  test(
    'confirmation is rejected if another client closed the meeting',
    () async {
      await first.open('Liqa fixture');
      await first.scan(qrFixture);
      await repository.close('group', 'session');
      expect(await first.save(AttendanceStatus.hadir), isFalse);
      expect(repository.rows, isEmpty);
      expect(first.canScan, isFalse);
      expect(first.participant, isNull);
      expect(first.notice, contains('berakhir'));
    },
  );

  test(
    'ambiguous response restores snapshot and edit/delete reconcile visibly',
    () async {
      await first.open('Liqa fixture');
      await first.scan(qrFixture);
      repository.timeoutAfterCommit = true;
      expect(await first.save(AttendanceStatus.hadir), isFalse);
      expect(first.existing?.status, AttendanceStatus.hadir);
      expect(repository.rows, hasLength(1));
      expect(await first.save(AttendanceStatus.izin), isTrue);
      await first.scan(qrFixture);
      expect(first.existing?.status, AttendanceStatus.izin);
      expect(await first.remove(), isTrue);
      expect(repository.rows, isEmpty);
    },
  );

  test('session events refresh scope after another client closes the active session', () async {
    await first.open('Liqa fixture');
    await repository.close('group', 'session');
    repository.events.add(null);
    await Future<void>.delayed(const Duration(milliseconds: 270));
    expect(first.meeting?.open, isFalse);
    expect(first.canScan, isFalse);
  });

  test(
    'Realtime bursts queue one follow-up read without overlapping snapshots',
    () async {
      await first.open('Liqa fixture');
      final initialReads = repository.activeReads;
      final gate = Completer<void>();
      final started = Completer<void>();
      repository.onRead = () async {
        if (!started.isCompleted) started.complete();
        await gate.future;
      };

      final initial = first.reload();
      await started.future;
      for (var i = 0; i < 30; i++) {
        repository.events.add(null);
      }
      await Future<void>.delayed(const Duration(milliseconds: 250));
      expect(repository.activeReads, initialReads + 1);

      final followUp = Completer<void>();
      repository.onRead = () async => followUp.complete();
      await repository.close('group', 'session');
      gate.complete();
      await initial;
      await followUp.future.timeout(const Duration(seconds: 2));
      await Future<void>.delayed(Duration.zero);
      expect(repository.activeReads, initialReads + 2);
      expect(first.meeting?.open, isFalse);
    },
  );

  testWidgets('member card renders raw compatible QR with a PNG share action', (
    tester,
  ) async {
    tester.view.physicalSize = const Size(432, 960);
    tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.resetPhysicalSize);
    addTearDown(tester.view.resetDevicePixelRatio);
    await tester.pumpWidget(
      MaterialApp(
        home: MemberQrPage(
          repository: repository,
          profile: const Profile(
            id: 'participant',
            name: 'Peserta Uji',
            role: Role.member,
            status: AccountStatus.active,
            groupName: 'Kelompok Uji',
          ),
        ),
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('Bagikan atau simpan PNG'), findsOneWidget);

    const output = String.fromEnvironment('QR_FIXTURE_PNG');
    if (output.isNotEmpty) {
      var card = tester.renderObject(find.text('Kartu Absensi'));
      while (card is! RenderRepaintBoundary) {
        card = card.parent!;
      }
      final boundary = card;
      await tester.runAsync(() async {
        final image = await boundary.toImage(pixelRatio: 2);
        final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
        image.dispose();
        await File(output).writeAsBytes(bytes!.buffer.asUint8List());
      });
    }
  });
}

class _Fixture implements AttendanceRepository {
  final events = StreamController<void>.broadcast();
  final rows = <(String, String), CheckIn>{};
  Meeting? current;
  int lookups = 0;
  int activeReads = 0;
  Future<void> Function()? onRead;
  bool timeoutAfterCommit = false;

  @override
  bool get writesEnabled => true;

  @override
  Future<String?> myQr() async => qrFixture;

  @override
  Future<Meeting?> active(String groupId) async {
    activeReads++;
    final snapshot = current;
    await onRead?.call();
    return snapshot?.open == true ? snapshot : null;
  }

  @override
  Future<Meeting?> meeting(String groupId, String meetingId) async =>
      current?.id == meetingId ? current : null;

  @override
  Future<Meeting> open(String groupId, String title) async => current ??= (
    id: 'session',
    title: title,
    date: '2026-12-01',
    groupName: 'Kelompok Uji',
    openedAt: null,
    closedAt: null,
    open: true,
  );

  @override
  Future<Meeting> close(String groupId, String meetingId) async => current = (
    id: meetingId,
    title: current!.title,
    date: current!.date,
    groupName: current!.groupName,
    openedAt: null,
    closedAt: null,
    open: false,
  );

  @override
  Future<Participant?> resolve(String groupId, String token) async {
    lookups++;
    return (id: token, name: 'Peserta Uji', nim: null);
  }

  @override
  Future<List<CheckIn>> checkIns(String meetingId) async => rows.entries
      .where((entry) => entry.key.$1 == meetingId)
      .map((entry) => entry.value)
      .toList();

  @override
  Future<CheckIn?> checkIn(String meetingId, String participantId) async =>
      rows[(meetingId, participantId)];

  void _verify(String groupId, String meetingId) {
    if (groupId != 'group' ||
        current?.id != meetingId ||
        current?.open != true) {
      throw const AttendanceIssue('Sesi sudah berakhir.');
    }
  }

  @override
  Future<void> insert(
    String groupId,
    String meetingId,
    String participantId,
    AttendanceStatus status,
  ) async {
    _verify(groupId, meetingId);
    final key = (meetingId, participantId);
    if (rows.containsKey(key)) {
      throw const AttendanceIssue('Duplicate attendance');
    }
    rows[key] = (
      participantId: participantId,
      name: 'Peserta Uji',
      status: status,
      recordedAt: null,
    );
    if (timeoutAfterCommit) {
      timeoutAfterCommit = false;
      throw TimeoutException('Fixture committed before timeout');
    }
  }

  @override
  Future<void> update(
    String groupId,
    String meetingId,
    String participantId,
    AttendanceStatus status,
  ) async {
    _verify(groupId, meetingId);
    rows[(meetingId, participantId)] = (
      participantId: participantId,
      name: 'Peserta Uji',
      status: status,
      recordedAt: null,
    );
  }

  @override
  Future<void> delete(
    String groupId,
    String meetingId,
    String participantId,
  ) async {
    _verify(groupId, meetingId);
    rows.remove((meetingId, participantId));
  }

  @override
  Stream<void> changes(String groupId, {String? meetingId}) => events.stream;

  @override
  Future<List<HistoryEntry>> memberHistory(String userId, int offset) async =>
      [];

  @override
  Future<List<Meeting>> mentorHistory(String groupId, int offset) async => [];
}

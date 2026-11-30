import 'package:flutter_riverpod/flutter_riverpod.dart';

enum AttendanceStatus {
  hadir('Hadir'),
  izin('Izin'),
  alpa('Alpa');

  const AttendanceStatus(this.label);
  final String label;
}

typedef Meeting = ({
  String id,
  String title,
  String date,
  String? groupName,
  DateTime? openedAt,
  DateTime? closedAt,
  bool open,
});
typedef Participant = ({String id, String name, String? nim});
typedef CheckIn = ({
  String participantId,
  String? name,
  AttendanceStatus? status,
  DateTime? recordedAt,
});
typedef HistoryEntry = ({Meeting meeting, CheckIn attendance});

class AttendanceIssue implements Exception {
  const AttendanceIssue(this.message);
  final String message;
}

abstract interface class AttendanceRepository {
  bool get writesEnabled;
  Future<String?> myQr();
  Future<List<HistoryEntry>> memberHistory(String userId, int offset);
  Future<List<Meeting>> mentorHistory(String groupId, int offset);
  Future<Meeting?> active(String groupId);
  Future<Meeting?> meeting(String groupId, String meetingId);
  Future<Meeting> open(String groupId, String title);
  Future<Meeting> close(String groupId, String meetingId);
  Future<Participant?> resolve(String groupId, String token);
  Future<List<CheckIn>> checkIns(String meetingId);
  Future<CheckIn?> checkIn(String meetingId, String participantId);
  Future<void> insert(
    String groupId,
    String meetingId,
    String participantId,
    AttendanceStatus status,
  );
  Future<void> update(
    String groupId,
    String meetingId,
    String participantId,
    AttendanceStatus status,
  );
  Future<void> delete(String groupId, String meetingId, String participantId);
  Stream<void> changes(String groupId, {String? meetingId});
}

final attendanceRepositoryProvider = Provider<AttendanceRepository?>(
  (_) => null,
);

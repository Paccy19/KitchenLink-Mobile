import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/network/api_client.dart';
import '../../core/network/json.dart';
import '../../core/providers.dart';
import '../auth/application/session.dart';

/// Who is signed in to the kitchen: the kitchen account itself, or a team
/// member (with what their role lets them do). From `/vendor/auth/me`.
class KitchenMe {
  const KitchenMe({
    this.staffId,
    this.staffName = '',
    this.isAdmin = false,
    this.permissions = const {},
  });

  factory KitchenMe.fromJson(Json json) {
    final staff = json['staff'] is Map ? asJson(json['staff']) : null;
    final access = asJson(json['access']);
    return KitchenMe(
      staffId: staff == null ? null : str(staff['id']),
      staffName: staff == null ? '' : str(staff['name']),
      isAdmin: access.isEmpty || boolOf(access['is_admin']),
      permissions: asJson(access['permissions']).keys.toSet(),
    );
  }

  /// Null for the kitchen account (it doesn't clock in).
  final String? staffId;
  final String staffName;
  final bool isAdmin;
  final Set<String> permissions;

  bool get isStaff => staffId != null;
  bool can(String permission) => isAdmin || permissions.contains(permission);
  bool get managesAttendance => can('staff.attendance');
}

/// One clocking, with how it compares to what was expected (the server decides).
class AttendanceEntry {
  const AttendanceEntry({
    required this.id,
    required this.clockInAt,
    this.clockOutAt,
    this.inStatus = 'unscheduled',
    this.inLabel = '',
    this.outStatus,
    this.outLabel,
    this.lateMinutes = 0,
    this.earlyMinutes = 0,
    this.leftEarlyMinutes = 0,
    this.overtimeMinutes = 0,
    this.clockedInBy = '',
  });

  factory AttendanceEntry.fromJson(Json json) => AttendanceEntry(
    id: str(json['id']),
    clockInAt: dateOrNull(json['clock_in_at']) ?? DateTime.now(),
    clockOutAt: dateOrNull(json['clock_out_at']),
    inStatus: str(json['in_status'], 'unscheduled'),
    inLabel: str(json['in_status_label']),
    outStatus: strOrNull(json['out_status']),
    outLabel: strOrNull(json['out_status_label']),
    lateMinutes: intOf(json['late_minutes']),
    earlyMinutes: intOf(json['early_minutes']),
    leftEarlyMinutes: intOf(json['left_early_minutes']),
    overtimeMinutes: intOf(json['overtime_minutes']),
    clockedInBy: str(json['clocked_in_by']),
  );

  final String id;
  final DateTime clockInAt;
  final DateTime? clockOutAt;
  final String inStatus;
  final String inLabel;
  final String? outStatus;
  final String? outLabel;
  final int lateMinutes;
  final int earlyMinutes;
  final int leftEarlyMinutes;
  final int overtimeMinutes;
  final String clockedInBy;

  /// "Late 12 min", "On time", "Early 40 min".
  String get inText => inStatus == 'late'
      ? '$inLabel $lateMinutes min'
      : inStatus == 'early'
      ? '$inLabel $earlyMinutes min'
      : inLabel;

  /// "Left early 30 min", "Overtime 20 min", "On time" (null while working).
  String? get outText => outStatus == null
      ? null
      : outStatus == 'left_early'
      ? '$outLabel $leftEarlyMinutes min'
      : outStatus == 'overtime'
      ? '$outLabel $overtimeMinutes min'
      : outLabel;
}

class ExpectedHours {
  const ExpectedHours({
    required this.start,
    required this.end,
    this.source = '',
  });

  static ExpectedHours? fromJson(Object? raw) {
    if (raw is! Map) return null;
    final json = asJson(raw);
    final start = dateOrNull(json['start']);
    final end = dateOrNull(json['end']);
    if (start == null || end == null) return null;
    return ExpectedHours(start: start, end: end, source: str(json['source']));
  }

  final DateTime start;
  final DateTime end;
  final String source;
}

/// The signed-in team member's own state: clocked in or not, and when they are expected.
class MyAttendance {
  const MyAttendance({required this.clockedIn, this.entry, this.expected});

  factory MyAttendance.fromJson(Json json) => MyAttendance(
    clockedIn: boolOf(json['clocked_in']),
    entry: json['entry'] is Map
        ? AttendanceEntry.fromJson(asJson(json['entry']))
        : null,
    expected: ExpectedHours.fromJson(json['expected']),
  );

  final bool clockedIn;
  final AttendanceEntry? entry;
  final ExpectedHours? expected;
}

/// One person on the day's board.
class BoardRow {
  const BoardRow({
    required this.staffId,
    required this.name,
    this.roles = const [],
    this.expected,
    this.entries = const [],
    this.status = 'off',
    this.statusLabel = '',
    this.workedMinutes = 0,
    this.canClockIn = false,
    this.canClockOut = false,
  });

  factory BoardRow.fromJson(Json json) => BoardRow(
    staffId: str(json['staff_id']),
    name: str(json['name']),
    roles: [
      for (final r
          in (json['roles'] is List ? json['roles'] as List : const []))
        str(r),
    ],
    expected: ExpectedHours.fromJson(json['expected']),
    entries: [
      for (final e in asJsonList(json['entries'])) AttendanceEntry.fromJson(e),
    ],
    status: str(json['status'], 'off'),
    statusLabel: str(json['status_label']),
    workedMinutes: intOf(json['worked_minutes']),
    canClockIn: boolOf(json['can_clock_in']),
    canClockOut: boolOf(json['can_clock_out']),
  );

  final String staffId;
  final String name;
  final List<String> roles;
  final ExpectedHours? expected;
  final List<AttendanceEntry> entries;
  final String status;
  final String statusLabel;
  final int workedMinutes;
  final bool canClockIn;
  final bool canClockOut;
}

class AttendanceBoard {
  const AttendanceBoard({required this.rows, this.counts = const {}});

  factory AttendanceBoard.fromJson(Json json) => AttendanceBoard(
    rows: [for (final r in asJsonList(json['staff'])) BoardRow.fromJson(r)],
    counts: {
      for (final e in asJson(json['counts']).entries) e.key: intOf(e.value),
    },
  );

  final List<BoardRow> rows;
  final Map<String, int> counts;
}

/// The same calls as the website's `kitchenApi` attendance functions.
class AttendanceRepository {
  const AttendanceRepository(this._api);
  final ApiClient _api;

  Future<KitchenMe> me() async =>
      KitchenMe.fromJson(asJson(await _api.get('/vendor/auth/me')));
  Future<MyAttendance> mine() async =>
      MyAttendance.fromJson(asJson(await _api.get('/vendor/attendance/me')));
  Future<AttendanceEntry> clockIn() async => AttendanceEntry.fromJson(
    asJson(
      await _api.post('/vendor/attendance/clock-in', data: <String, dynamic>{}),
    ),
  );
  Future<AttendanceEntry> clockOut() async => AttendanceEntry.fromJson(
    asJson(await _api.post('/vendor/attendance/clock-out')),
  );
  Future<AttendanceBoard> board() async => AttendanceBoard.fromJson(
    asJson(await _api.get('/vendor/attendance/board')),
  );
  Future<void> clockInFor(String staffId) => _api.post(
    '/vendor/attendance/staff/$staffId/clock-in',
    data: <String, dynamic>{},
  );
  Future<void> clockOutFor(String staffId) =>
      _api.post('/vendor/attendance/staff/$staffId/clock-out');
}

final attendanceRepositoryProvider = Provider(
  (ref) => AttendanceRepository(ref.watch(apiClientProvider)),
);

/// Who is signed in (reloaded when the session changes).
final kitchenMeProvider = FutureProvider<KitchenMe>((ref) {
  ref.watch(sessionProvider.select((s) => s.vendor?.id));
  return ref.read(attendanceRepositoryProvider).me();
});

final myAttendanceProvider = FutureProvider.autoDispose<MyAttendance>(
  (ref) => ref.read(attendanceRepositoryProvider).mine(),
);

final attendanceBoardProvider = FutureProvider.autoDispose<AttendanceBoard>(
  (ref) => ref.read(attendanceRepositoryProvider).board(),
);

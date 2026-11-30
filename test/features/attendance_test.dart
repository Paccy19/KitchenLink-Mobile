import 'package:flutter_test/flutter_test.dart';
import 'package:kitchenlink_mobile/features/attendance/attendance_repository.dart';

void main() {
  test('the kitchen account is not a team member and manages attendance', () {
    final me = KitchenMe.fromJson({'vendor': {}, 'access': {'is_admin': true, 'permissions': {}}, 'staff': null});
    expect(me.isStaff, isFalse);
    expect(me.managesAttendance, isTrue);
  });

  test('a server clocks in but does not manage attendance', () {
    final me = KitchenMe.fromJson({
      'staff': {'id': 's1', 'name': 'Amina'},
      'access': {'is_admin': false, 'permissions': {'service.serve': 'all', 'orders.view': ['d1']}},
    });
    expect(me.isStaff, isTrue);
    expect(me.staffName, 'Amina');
    expect(me.managesAttendance, isFalse);
    expect(me.can('orders.view'), isTrue);
  });

  test('clockings read the server\'s verdict', () {
    final late = AttendanceEntry.fromJson({
      'id': 'a1', 'clock_in_at': '2026-11-30T05:12:00.000Z', 'clock_out_at': '2026-11-30T13:40:00.000Z',
      'in_status': 'late', 'in_status_label': 'Late', 'late_minutes': 12,
      'out_status': 'overtime', 'out_status_label': 'Overtime', 'overtime_minutes': 40,
    });
    expect(late.inText, 'Late 12 min');
    expect(late.outText, 'Overtime 40 min');
    final working = AttendanceEntry.fromJson({'id': 'a2', 'clock_in_at': '2026-11-30T05:00:00.000Z', 'in_status': 'on_time', 'in_status_label': 'On time'});
    expect(working.inText, 'On time');
    expect(working.outText, isNull);
  });

  test('the board rows say who can be clocked in or out', () {
    final board = AttendanceBoard.fromJson({
      'counts': {'scheduled': 2, 'working': 1},
      'staff': [
        {'staff_id': 's1', 'name': 'Amina', 'roles': ['Server / Waiter'], 'status': 'working', 'status_label': 'Working', 'can_clock_out': true,
         'expected': {'start': '2026-11-30T05:00:00.000Z', 'end': '2026-11-30T13:00:00.000Z', 'source': 'work_hours'},
         'entries': [{'id': 'a1', 'clock_in_at': '2026-11-30T05:02:00.000Z', 'in_status': 'on_time', 'in_status_label': 'On time'}]},
        {'staff_id': 's2', 'name': 'Bosco', 'status': 'off', 'status_label': 'Not scheduled', 'can_clock_in': true, 'expected': null, 'entries': []},
      ],
    });
    expect(board.counts['working'], 1);
    expect(board.rows.first.canClockOut, isTrue);
    expect(board.rows.first.expected?.source, 'work_hours');
    expect(board.rows.last.expected, isNull);
    expect(board.rows.last.canClockIn, isTrue);
  });
}

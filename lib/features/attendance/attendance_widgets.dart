import 'package:flutter/material.dart' hide Text;
import '../../i18n/kl_text.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../core/utils/formatters.dart';
import '../../core/widgets/components.dart';
import '../../core/widgets/feedback.dart';
import '../ops/attendance_more.dart';
import '../ops/ops_kit.dart' show Segments, workspaceProvider;
import 'attendance_repository.dart';

Tone _inTone(String status) => switch (status) {
  'on_time' => Tone.success,
  'late' => Tone.danger,
  'early' => Tone.info,
  _ => Tone.neutral,
};
Tone _outTone(String? status) => switch (status) {
  'on_time' => Tone.success,
  'left_early' => Tone.warning,
  'overtime' => Tone.info,
  _ => Tone.neutral,
};
Tone _statusTone(String status) => switch (status) {
  'working' => Tone.success,
  'missing' || 'absent' => Tone.danger,
  'due' => Tone.info,
  _ => Tone.neutral,
};
String _hours(int minutes) =>
    '${minutes ~/ 60}h ${(minutes % 60).toString().padLeft(2, '0')}m';
String _span(ExpectedHours? e) => e == null
    ? 'Not scheduled today'
    : '${formatTime(e.start)}–${formatTime(e.end)}';

/// The dashboard card for a team member: clocked in or not, when they are
/// expected, and one button. The server says whether it was on time.
class ClockCard extends ConsumerStatefulWidget {
  const ClockCard({super.key});

  @override
  ConsumerState<ClockCard> createState() => _ClockCardState();
}

class _ClockCardState extends ConsumerState<ClockCard> {
  bool _busy = false;

  Future<void> _clock(bool clockIn) async {
    if (_busy) return;
    setState(() => _busy = true);
    final repo = ref.read(attendanceRepositoryProvider);
    final entry = await runAction(
      context,
      () => clockIn ? repo.clockIn() : repo.clockOut(),
    );
    if (entry != null && mounted) {
      showSuccess(
        context,
        clockIn
            ? 'Clocked in at ${formatTime(entry.clockInAt)} · ${entry.inText}'
            : 'Clocked out at ${formatTime(entry.clockOutAt)} · ${entry.outText ?? ''}',
      );
    }
    ref.invalidate(myAttendanceProvider);
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final me = ref.watch(kitchenMeProvider).value;
    if (me == null || !me.isStaff) return const SizedBox.shrink();
    final theme = Theme.of(context);
    final state = ref.watch(myAttendanceProvider);
    return AppCard(
      child: state.when(
        loading: () => const SizedBox(
          height: 64,
          child: Center(child: CircularProgressIndicator()),
        ),
        error: (error, _) => Row(
          children: [
            Expanded(
              child: Text(
                'Could not load your clocking.',
                style: theme.textTheme.bodyMedium,
              ),
            ),
            TextButton(
              onPressed: () => ref.invalidate(myAttendanceProvider),
              child: const Text('Try again'),
            ),
          ],
        ),
        data: (mine) => Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(
                  mine.clockedIn
                      ? Icons.timer_rounded
                      : Icons.timer_off_outlined,
                  color: theme.colorScheme.primary,
                ),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    mine.clockedIn
                        ? 'You are clocked in'
                        : 'You are clocked out',
                    style: theme.textTheme.titleMedium,
                  ),
                ),
                if (mine.entry != null)
                  StatusChip(
                    label: mine.entry!.inText,
                    tone: _inTone(mine.entry!.inStatus),
                    dense: true,
                  ),
              ],
            ),
            const SizedBox(height: 6),
            Text(
              mine.clockedIn && mine.entry != null
                  ? 'Since ${formatTime(mine.entry!.clockInAt)} · expected ${_span(mine.expected)}'
                  : 'Expected ${_span(mine.expected)}',
              style: theme.textTheme.bodyMedium?.copyWith(
                color: theme.colorScheme.onSurfaceVariant,
              ),
            ),
            const SizedBox(height: 12),
            SizedBox(
              width: double.infinity,
              child: mine.clockedIn
                  ? OutlinedButton.icon(
                      onPressed: _busy ? null : () => _clock(false),
                      icon: const Icon(Icons.logout_rounded),
                      label: const Text('Clock out'),
                    )
                  : FilledButton.icon(
                      onPressed: _busy ? null : () => _clock(true),
                      icon: const Icon(Icons.login_rounded),
                      label: const Text('Clock in'),
                    ),
            ),
          ],
        ),
      ),
    );
  }
}

/// More → Attendance: today's team, who is in, and clocking someone in or out
/// (for staff without a phone). For people who manage attendance.
class AttendanceScreen extends ConsumerStatefulWidget {
  const AttendanceScreen({super.key});

  @override
  ConsumerState<AttendanceScreen> createState() => _AttendanceScreenState();
}

class _AttendanceScreenState extends ConsumerState<AttendanceScreen> {
  String? _busy;

  /// Today / Register / Regular hours, like the website's attendance tab.
  String _view = 'today';

  Future<void> _clock(BoardRow row, bool clockIn) async {
    if (_busy != null) return;
    setState(() => _busy = row.staffId);
    final repo = ref.read(attendanceRepositoryProvider);
    await runAction(
      context,
      () => clockIn
          ? repo.clockInFor(row.staffId)
          : repo.clockOutFor(row.staffId),
      success: clockIn ? '${row.name} clocked in' : '${row.name} clocked out',
    );
    ref.invalidate(attendanceBoardProvider);
    if (mounted) setState(() => _busy = null);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final board = ref.watch(attendanceBoardProvider);
    final canSchedule =
        ref.watch(workspaceProvider).value?.canIn('staff.schedules') ?? false;
    final views = {
      'today': 'Today',
      'register': 'Register',
      if (canSchedule) 'hours': 'Regular hours',
    };
    final view = views.containsKey(_view) ? _view : 'today';
    return Scaffold(
      appBar: AppBar(
        title: Text(view == 'today' ? 'Attendance today' : 'Attendance'),
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
            child: SizedBox(
              width: double.infinity,
              child: Segments<String>(
                value: view,
                options: views,
                onChanged: (v) => setState(() => _view = v),
              ),
            ),
          ),
          Expanded(
            child: view == 'register'
                ? const AttendanceRegister()
                : view == 'hours'
                ? const RegularHours()
                : _today(context, theme, board),
          ),
        ],
      ),
    );
  }

  Widget _today(
    BuildContext context,
    ThemeData theme,
    AsyncValue<AttendanceBoard> board,
  ) {
    return board.when(
      loading: () => const SkeletonList(count: 4, height: 96),
      error: (error, _) => ErrorState(
        error: error,
        onRetry: () => ref.invalidate(attendanceBoardProvider),
      ),
      data: (data) => RefreshIndicator(
        onRefresh: () async => ref.invalidate(attendanceBoardProvider),
        child: ListView(
          physics: const AlwaysScrollableScrollPhysics(),
          padding: const EdgeInsets.all(16),
          children: [
            Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                StatusChip(
                  label: 'Scheduled ${data.counts['scheduled'] ?? 0}',
                  tone: Tone.neutral,
                ),
                StatusChip(
                  label: 'Working ${data.counts['working'] ?? 0}',
                  tone: Tone.success,
                ),
                StatusChip(
                  label: 'Late ${data.counts['late'] ?? 0}',
                  tone: (data.counts['late'] ?? 0) > 0
                      ? Tone.danger
                      : Tone.neutral,
                ),
                StatusChip(
                  label: 'Not in ${data.counts['absent'] ?? 0}',
                  tone: (data.counts['absent'] ?? 0) > 0
                      ? Tone.warning
                      : Tone.neutral,
                ),
              ],
            ),
            const SizedBox(height: 12),
            if (data.rows.isEmpty)
              const EmptyState(
                icon: Icons.groups_outlined,
                title: 'No team members yet',
              ),
            for (final row in data.rows) ...[
              AppCard(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                row.name,
                                style: theme.textTheme.titleMedium,
                              ),
                              if (row.roles.isNotEmpty)
                                Text(
                                  row.roles.join(', '),
                                  style: theme.textTheme.bodySmall?.copyWith(
                                    color: theme.colorScheme.onSurfaceVariant,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        StatusChip(
                          label: row.statusLabel,
                          tone: _statusTone(row.status),
                          dense: true,
                        ),
                      ],
                    ),
                    const SizedBox(height: 8),
                    Text(
                      'Scheduled ${_span(row.expected)}',
                      style: theme.textTheme.bodySmall,
                    ),
                    for (final e in row.entries)
                      Padding(
                        padding: const EdgeInsets.only(top: 6),
                        child: Wrap(
                          spacing: 6,
                          runSpacing: 4,
                          crossAxisAlignment: WrapCrossAlignment.center,
                          children: [
                            Text(
                              'In ${formatTime(e.clockInAt)}',
                              style: theme.textTheme.bodyMedium?.copyWith(
                                fontWeight: FontWeight.w700,
                              ),
                            ),
                            StatusChip(
                              label: e.inText,
                              tone: _inTone(e.inStatus),
                              dense: true,
                            ),
                            if (e.clockOutAt != null) ...[
                              Text(
                                'Out ${formatTime(e.clockOutAt)}',
                                style: theme.textTheme.bodyMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (e.outText != null)
                                StatusChip(
                                  label: e.outText!,
                                  tone: _outTone(e.outStatus),
                                  dense: true,
                                ),
                            ],
                          ],
                        ),
                      ),
                    if (row.workedMinutes > 0) ...[
                      const SizedBox(height: 6),
                      Text(
                        'Worked ${_hours(row.workedMinutes)}',
                        style: theme.textTheme.bodySmall,
                      ),
                    ],
                    if (row.canClockIn || row.canClockOut) ...[
                      const SizedBox(height: 10),
                      SizedBox(
                        width: double.infinity,
                        child: row.canClockOut
                            ? OutlinedButton.icon(
                                onPressed: _busy != null
                                    ? null
                                    : () => _clock(row, false),
                                icon: const Icon(Icons.logout_rounded),
                                label: const Text('Clock out'),
                              )
                            : FilledButton.icon(
                                onPressed: _busy != null
                                    ? null
                                    : () => _clock(row, true),
                                icon: const Icon(Icons.login_rounded),
                                label: const Text('Clock in'),
                              ),
                      ),
                    ],
                  ],
                ),
              ),
              const SizedBox(height: 10),
            ],
          ],
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';
import '../services/day_state.dart';
import '../theme.dart';
import 'widgets.dart';

/// What one date of a leave request is: the full day, the morning or evening half, or some hours.
class LeavePart {
  final String kind; // FULL | FIRST | SECOND | HOURS
  final TimeOfDay? from, to;
  const LeavePart(this.kind, [this.from, this.to]);
  static const full = LeavePart('FULL');

  static String _hm(TimeOfDay t) => '${t.hour.toString().padLeft(2, '0')}:${t.minute.toString().padLeft(2, '0')}';
  static int _m(TimeOfDay t) => t.hour * 60 + t.minute;

  /// As the server wants it.
  String get value => kind == 'HOURS' ? '${_hm(from!)}-${_hm(to!)}' : kind;
  int get minutes => kind != 'HOURS' ? 0 : (_m(to!) - _m(from!) + 1440) % 1440;
  bool get valid => kind != 'HOURS' || (from != null && to != null && minutes > 0);

  /// Days this counts, e.g. 0.25 for two of eight hours.
  double days(int fullMinutes) => switch (kind) { 'FULL' => 1, 'HOURS' => (minutes / fullMinutes).clamp(0, 1).toDouble(), _ => .5 };
}

/// The chosen dates, each with its own part. "Set all" changes every date at once.
class LeaveDays extends StatelessWidget {
  final Map<DateTime, LeavePart> days;
  final Map? shift;
  final ValueChanged<Map<DateTime, LeavePart>> onChanged;
  const LeaveDays({super.key, required this.days, required this.shift, required this.onChanged});

  static const _names = {'FULL': 'Full day', 'FIRST': 'Morning', 'SECOND': 'Evening', 'HOURS': 'Hours'};
  static final _box = OutlinedButton.styleFrom(minimumSize: const Size.fromHeight(40), padding: const EdgeInsets.symmetric(horizontal: 6), shape: const RoundedRectangleBorder(borderRadius: r6));
  int get fullMinutes => ((shift?['minWorkMinutes'] as num?)?.round() ?? 480).clamp(1, 1440);
  double get total => days.values.fold(0, (t, p) => t + p.days(fullMinutes));

  TimeOfDay _time(String key, String def) {
    final p = ((shift?[key] as String?) ?? def).split(':');
    return TimeOfDay(hour: int.parse(p[0]), minute: int.parse(p[1]));
  }

  /// Hours start as the first two hours of the shift; the employee changes them.
  LeavePart _part(String kind) {
    if (kind != 'HOURS') return LeavePart(kind);
    final s = _time('startTime', '09:30');
    return LeavePart(kind, s, TimeOfDay(hour: (s.hour + 2) % 24, minute: s.minute));
  }

  String _when(BuildContext c, LeavePart p) {
    final (morning, evening) = DayState.halves(shift);
    return switch (p.kind) {
      'FIRST' => 'On leave $morning (${hText(DayState.halfMinutes(shift))})',
      'SECOND' => 'On leave $evening (${hText(DayState.halfMinutes(shift))})',
      'HOURS' => p.valid ? 'On leave ${p.from!.format(c)} – ${p.to!.format(c)} (${hText(p.minutes)})' : 'The end must be after the start',
      _ => 'On leave the whole day, ${DayState.clock(shift?['startTime'] ?? '09:30')} – ${DayState.clock(shift?['endTime'] ?? '18:30')} (${hText(fullMinutes)})',
    };
  }

  /// Four buttons of the same width: always one line, also on a small phone.
  Widget _chips(String? selected, void Function(String) pick) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          for (final e in _names.entries)
            Expanded(child: Padding(
              padding: EdgeInsets.only(left: e.key == 'FULL' ? 0 : 6),
              child: Semantics(selected: selected == e.key, button: true, child: InkWell(
                borderRadius: r6,
                onTap: () => pick(e.key),
                child: Container(
                  height: 38,
                  alignment: Alignment.center,
                  padding: const EdgeInsets.symmetric(horizontal: 4),
                  decoration: BoxDecoration(color: selected == e.key ? C.primary : null, borderRadius: r6, border: Border.all(color: selected == e.key ? C.primary : C.border)),
                  child: FittedBox(fit: BoxFit.scaleDown, child: Text(e.value, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: selected == e.key ? Colors.white : C.text))),
                ),
              )),
            )),
        ]),
      );

  @override
  Widget build(BuildContext context) {
    final sorted = days.keys.toList()..sort();
    if (sorted.isEmpty) return const SizedBox.shrink();
    final kinds = days.values.map((p) => p.kind).toSet();
    void set(DateTime d, LeavePart p) => onChanged({...days, d: p});
    Future<void> time(DateTime d, bool start) async {
      final p = days[d]!, t = await showTimePicker(context: context, initialTime: start ? p.from! : p.to!);
      if (t != null) set(d, LeavePart('HOURS', start ? t : p.from, start ? p.to : t));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if (sorted.length > 1) ...[
        const Text('Set all dates to', style: TextStyle(color: C.muted, fontSize: 12)),
        _chips(kinds.length == 1 ? kinds.first : null, (k) => onChanged({for (final d in sorted) d: _part(k)})),
        const SizedBox(height: 6),
      ],
      for (final d in sorted)
        Container(
          key: ValueKey(d),
          margin: const EdgeInsets.only(bottom: 8),
          padding: const EdgeInsets.fromLTRB(12, 4, 12, 10),
          decoration: BoxDecoration(border: Border.all(color: C.border), borderRadius: r6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(DateFormat('EEE, d MMM yyyy').format(d), style: const TextStyle(fontWeight: FontWeight.w600))),
              Text('${_days(days[d]!.days(fullMinutes))} day', style: const TextStyle(color: C.primary, fontWeight: FontWeight.w600, fontSize: 13)),
              IconButton(tooltip: 'Remove this date', visualDensity: VisualDensity.compact, icon: const Icon(Icons.close, size: 18, color: C.muted), onPressed: () => onChanged({...days}..remove(d))),
            ]),
            _chips(days[d]!.kind, (k) => set(d, _part(k))),
            if (days[d]!.kind == 'HOURS')
              Row(children: [
                Expanded(child: OutlinedButton(style: _box, onPressed: () => time(d, true), child: Text('From ${days[d]!.from!.format(context)}'))),
                const SizedBox(width: 8),
                Expanded(child: OutlinedButton(style: _box, onPressed: () => time(d, false), child: Text('To ${days[d]!.to!.format(context)}'))),
              ]),
            const SizedBox(height: 4),
            Text(_when(context, days[d]!), style: TextStyle(fontSize: 12, color: days[d]!.valid ? C.muted : C.danger)),
          ]),
        ),
      Text('Total: ${_days(total)} day${total == 1 ? '' : 's'} of leave (${hText((total * fullMinutes).round())})', style: const TextStyle(fontWeight: FontWeight.w700)),
    ]);
  }

  static String _days(double n) => n == n.roundToDouble() ? '${n.round()}' : n.toStringAsFixed(2).replaceFirst(RegExp(r'0$'), '');
}

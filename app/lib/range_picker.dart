import 'package:flutter/material.dart';

import 'theme.dart';

/// Custom date-range dialog with draggable start/end handles on the calendar.
Future<DateTimeRange?> showElevateRangePicker({
  required BuildContext context,
  required DateTime firstDate,
  required DateTime lastDate,
  DateTimeRange? initialDateRange,
}) {
  return showDialog<DateTimeRange>(
    context: context,
    builder: (ctx) => _ElevateRangeDialog(
      firstDate: DateTime(firstDate.year, firstDate.month, firstDate.day),
      lastDate: DateTime(lastDate.year, lastDate.month, lastDate.day),
      initial: initialDateRange,
    ),
  );
}

enum _DragEdge { start, end }

class _ElevateRangeDialog extends StatefulWidget {
  final DateTime firstDate;
  final DateTime lastDate;
  final DateTimeRange? initial;

  const _ElevateRangeDialog({
    required this.firstDate,
    required this.lastDate,
    this.initial,
  });

  @override
  State<_ElevateRangeDialog> createState() => _ElevateRangeDialogState();
}

class _ElevateRangeDialogState extends State<_ElevateRangeDialog> {
  late DateTime _month;
  DateTime? _start;
  DateTime? _end;
  _DragEdge? _dragging;
  final GlobalKey _gridKey = GlobalKey();

  static const _weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

  @override
  void initState() {
    super.initState();
    final init = widget.initial;
    if (init != null) {
      _start = DateTime(init.start.year, init.start.month, init.start.day);
      _end = DateTime(init.end.year, init.end.month, init.end.day);
      _month = DateTime(_start!.year, _start!.month);
    } else {
      _month = DateTime(widget.lastDate.year, widget.lastDate.month);
    }
  }

  bool _inBounds(DateTime d) =>
      !d.isBefore(widget.firstDate) && !d.isAfter(widget.lastDate);

  void _tapDay(DateTime day) {
    if (!_inBounds(day)) return;
    setState(() {
      if (_start == null || (_start != null && _end != null)) {
        _start = day;
        _end = null;
      } else {
        if (day.isBefore(_start!)) {
          _end = _start;
          _start = day;
        } else {
          _end = day;
        }
      }
    });
  }

  void _applyDrag(DateTime day) {
    if (!_inBounds(day) || _dragging == null) return;
    setState(() {
      if (_dragging == _DragEdge.start) {
        if (_end != null && day.isAfter(_end!)) {
          _start = _end;
          _end = day;
          _dragging = _DragEdge.end;
        } else {
          _start = day;
          _end ??= day;
        }
      } else {
        if (_start != null && day.isBefore(_start!)) {
          _end = _start;
          _start = day;
          _dragging = _DragEdge.start;
        } else {
          _end = day;
          _start ??= day;
        }
      }
    });
  }

  DateTime? _dayAtGlobal(Offset global) {
    final box = _gridKey.currentContext?.findRenderObject() as RenderBox?;
    if (box == null || !box.hasSize) return null;
    final local = box.globalToLocal(global);
    if (local.dx < 0 ||
        local.dy < 0 ||
        local.dx > box.size.width ||
        local.dy > box.size.height) {
      return null;
    }
    final cellW = box.size.width / 7;
    final cellH = box.size.height / 6;
    final col = (local.dx / cellW).floor().clamp(0, 6);
    final row = (local.dy / cellH).floor().clamp(0, 5);
    final first = DateTime(_month.year, _month.month, 1);
    final lead = (first.weekday - 1) % 7;
    final index = row * 7 + col;
    final dayNum = index - lead + 1;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;
    if (dayNum < 1 || dayNum > daysInMonth) return null;
    return DateTime(_month.year, _month.month, dayNum);
  }

  void _shiftMonth(int delta) {
    final next = DateTime(_month.year, _month.month + delta);
    final minMonth = DateTime(widget.firstDate.year, widget.firstDate.month);
    final maxMonth = DateTime(widget.lastDate.year, widget.lastDate.month);
    if (next.isBefore(minMonth) || next.isAfter(maxMonth)) return;
    setState(() => _month = next);
  }

  String _fmt(DateTime? d) {
    if (d == null) return '—';
    const months = [
      'Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun',
      'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec',
    ];
    return '${d.day} ${months[d.month - 1]} ${d.year}';
  }

  @override
  Widget build(BuildContext context) {
    final monthLabel =
        '${_monthName(_month.month)} ${_month.year}';
    final canConfirm = _start != null && _end != null;

    return Dialog(
      backgroundColor: PesaColors.surface,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(24)),
      insetPadding: const EdgeInsets.symmetric(horizontal: 18, vertical: 24),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 18, 16, 14),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            Text('Select range', style: elevateTitle(size: 20)),
            const SizedBox(height: 6),
            Text(
              'Drag the ends to adjust the period',
              style: elevateBody(size: 12, color: PesaColors.textMuted),
              textAlign: TextAlign.center,
            ),
            const SizedBox(height: 14),
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
              decoration: BoxDecoration(
                color: PesaColors.surface2,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: PesaColors.line),
              ),
              child: Row(
                children: [
                  Expanded(
                    child: Text(
                      _fmt(_start),
                      style: elevateBody(weight: FontWeight.w700),
                      textAlign: TextAlign.center,
                    ),
                  ),
                  Text('→',
                      style: elevateBody(color: PesaColors.lime)),
                  Expanded(
                    child: Text(
                      _fmt(_end ?? _start),
                      style: elevateBody(weight: FontWeight.w700),
                      textAlign: TextAlign.center,
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 12),
            Row(
              children: [
                IconButton(
                  onPressed: () => _shiftMonth(-1),
                  icon: const Icon(Icons.chevron_left_rounded),
                  color: PesaColors.lime,
                ),
                Expanded(
                  child: Text(
                    monthLabel,
                    textAlign: TextAlign.center,
                    style: elevateTitle(size: 17),
                  ),
                ),
                IconButton(
                  onPressed: () => _shiftMonth(1),
                  icon: const Icon(Icons.chevron_right_rounded),
                  color: PesaColors.lime,
                ),
              ],
            ),
            const SizedBox(height: 4),
            Row(
              children: [
                for (final w in _weekdays)
                  Expanded(
                    child: Text(
                      w,
                      textAlign: TextAlign.center,
                      style: elevateBody(
                        size: 12,
                        weight: FontWeight.w700,
                        color: PesaColors.textMuted,
                      ),
                    ),
                  ),
              ],
            ),
            const SizedBox(height: 6),
            AspectRatio(
              aspectRatio: 7 / 6,
              child: Listener(
                onPointerMove: (e) {
                  if (_dragging == null) return;
                  final day = _dayAtGlobal(e.position);
                  if (day != null) _applyDrag(day);
                },
                onPointerUp: (_) => setState(() => _dragging = null),
                onPointerCancel: (_) => setState(() => _dragging = null),
                child: GridView.builder(
                  key: _gridKey,
                  physics: const NeverScrollableScrollPhysics(),
                  gridDelegate: const SliverGridDelegateWithFixedCrossAxisCount(
                    crossAxisCount: 7,
                  ),
                  itemCount: 42,
                  itemBuilder: (_, i) => _dayCell(i),
                ),
              ),
            ),
            const SizedBox(height: 10),
            Row(
              children: [
                TextButton(
                  onPressed: () => Navigator.pop(context),
                  child: Text('Cancel',
                      style: elevateBody(
                          weight: FontWeight.w700,
                          color: PesaColors.textMuted)),
                ),
                const Spacer(),
                FilledButton(
                  onPressed: !canConfirm
                      ? null
                      : () {
                          Navigator.pop(
                            context,
                            DateTimeRange(start: _start!, end: _end!),
                          );
                        },
                  style: FilledButton.styleFrom(
                    backgroundColor: PesaColors.lime,
                    foregroundColor: PesaColors.voidBg,
                    disabledBackgroundColor: PesaColors.surface2,
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(14),
                    ),
                    padding: const EdgeInsets.symmetric(
                        horizontal: 22, vertical: 12),
                  ),
                  child: Text('Apply',
                      style: elevateBody(
                          weight: FontWeight.w800,
                          color: PesaColors.onCta)),
                ),
              ],
            ),
          ],
        ),
      ),
    );
  }

  Widget _dayCell(int index) {
    final first = DateTime(_month.year, _month.month, 1);
    final lead = (first.weekday - 1) % 7;
    final dayNum = index - lead + 1;
    final daysInMonth = DateTime(_month.year, _month.month + 1, 0).day;

    if (dayNum < 1 || dayNum > daysInMonth) {
      return const SizedBox.shrink();
    }

    final day = DateTime(_month.year, _month.month, dayNum);
    final enabled = _inBounds(day);
    final start = _start;
    final end = _end ?? _start;
    final isStart = start != null && _sameDay(day, start);
    final isEnd = end != null && _sameDay(day, end);
    final inRange = start != null &&
        end != null &&
        !day.isBefore(start) &&
        !day.isAfter(end);
    final isEdge = isStart || isEnd;
    final single = isStart && isEnd;

    Color? band;
    if (inRange && !isEdge) {
      band = PesaColors.lime.withValues(alpha: 0.18);
    } else if (inRange && isStart && !single) {
      band = PesaColors.lime.withValues(alpha: 0.18);
    } else if (inRange && isEnd && !single) {
      band = PesaColors.lime.withValues(alpha: 0.18);
    }

    BorderRadius? bandRadius;
    if (inRange && !single) {
      if (isStart) {
        bandRadius = const BorderRadius.horizontal(left: Radius.circular(20));
      } else if (isEnd) {
        bandRadius = const BorderRadius.horizontal(right: Radius.circular(20));
      }
    }

    return GestureDetector(
      onTap: enabled ? () => _tapDay(day) : null,
      onLongPressStart: enabled && isEdge
          ? (_) => setState(() {
                _dragging = isStart ? _DragEdge.start : _DragEdge.end;
              })
          : null,
      onPanStart: enabled && isEdge
          ? (_) => setState(() {
                _dragging = isStart ? _DragEdge.start : _DragEdge.end;
              })
          : null,
      child: Stack(
        alignment: Alignment.center,
        children: [
          if (band != null)
            Positioned.fill(
              child: Align(
                alignment: Alignment.center,
                child: Container(
                  height: 36,
                  margin: EdgeInsets.only(
                    left: isStart && !single ? 18 : 0,
                    right: isEnd && !single ? 18 : 0,
                  ),
                  decoration: BoxDecoration(
                    color: band,
                    borderRadius: bandRadius,
                  ),
                ),
              ),
            ),
          AnimatedContainer(
            duration: const Duration(milliseconds: 120),
            width: isEdge ? 38 : 34,
            height: isEdge ? 38 : 34,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: isEdge ? PesaColors.lime : Colors.transparent,
              border: isEdge
                  ? Border.all(color: PesaColors.lime, width: 2)
                  : null,
              boxShadow: isEdge
                  ? [
                      BoxShadow(
                        color: PesaColors.lime.withValues(alpha: 0.28),
                        blurRadius: 8,
                        offset: const Offset(0, 3),
                      ),
                    ]
                  : null,
            ),
            alignment: Alignment.center,
            child: Text(
              '$dayNum',
              style: elevateBody(
                size: 14,
                weight: isEdge || inRange ? FontWeight.w800 : FontWeight.w600,
                color: !enabled
                    ? PesaColors.textMuted.withValues(alpha: 0.35)
                    : (isEdge
                        ? PesaColors.voidBg
                        : (inRange ? PesaColors.lime : PesaColors.text)),
              ),
            ),
          ),
          if (isEdge)
            Positioned(
              bottom: 2,
              child: Container(
                width: 14,
                height: 4,
                decoration: BoxDecoration(
                  color: PesaColors.voidBg.withValues(alpha: 0.35),
                  borderRadius: BorderRadius.circular(4),
                ),
              ),
            ),
        ],
      ),
    );
  }

  bool _sameDay(DateTime a, DateTime b) =>
      a.year == b.year && a.month == b.month && a.day == b.day;

  String _monthName(int m) => const [
        'January',
        'February',
        'March',
        'April',
        'May',
        'June',
        'July',
        'August',
        'September',
        'October',
        'November',
        'December',
      ][m - 1];
}

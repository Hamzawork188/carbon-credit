import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

class TreeMeasurementExpiryBuilder extends StatelessWidget {
  const TreeMeasurementExpiryBuilder({
    required this.nextDueAt,
    required this.builder,
    super.key,
  });

  final DateTime? nextDueAt;
  final Widget Function(BuildContext context, bool locked, DateTime now)
  builder;

  @override
  Widget build(BuildContext context) {
    return TreeMeasurementClockBuilder(
      builder: (context, now) {
        final due = nextDueAt?.toUtc();
        final locked = due != null && !due.isAfter(now);
        return builder(context, locked, now);
      },
    );
  }
}

class TreeMeasurementClockBuilder extends StatelessWidget {
  const TreeMeasurementClockBuilder({required this.builder, super.key});

  final Widget Function(BuildContext context, DateTime now) builder;

  @override
  Widget build(BuildContext context) {
    return ValueListenableBuilder<DateTime>(
      valueListenable: TreeMeasurementCountdown.clock,
      builder: (context, now, _) => builder(context, now),
    );
  }
}

/// A single app-wide clock keeps all tree countdown labels live without
/// allocating one periodic timer per card.
class TreeMeasurementCountdown extends StatefulWidget {
  const TreeMeasurementCountdown({
    required this.nextDueAt,
    this.compact = false,
    super.key,
  });

  final DateTime? nextDueAt;
  final bool compact;

  static final _TreeMeasurementClock _clock = _TreeMeasurementClock();
  static ValueListenable<DateTime> get clock => _clock;

  @override
  State<TreeMeasurementCountdown> createState() =>
      _TreeMeasurementCountdownState();
}

class _TreeMeasurementCountdownState extends State<TreeMeasurementCountdown> {
  @override
  void initState() {
    super.initState();
  }

  @override
  Widget build(BuildContext context) => ValueListenableBuilder<DateTime>(
    valueListenable: TreeMeasurementCountdown._clock,
    builder: (context, now, _) {
      final due = widget.nextDueAt?.toUtc();
      final remaining = due?.difference(now);
      final expired = due != null && !due.isAfter(now);
      final days = remaining == null ? 0 : remaining.inDays;
      final Color color;
      final String text;
      if (due == null) {
        color = Colors.blueGrey;
        text = 'Awaiting approval';
      } else if (expired) {
        color = Colors.red.shade700;
        text = 'Expired';
      } else if (remaining != null && remaining <= const Duration(days: 7)) {
        color = Colors.deepOrange.shade700;
        text = 'Due in ${days == 0 ? '<1' : days}d';
      } else {
        color = Colors.green.shade700;
        text = 'Due in ${days}d';
      }
      return Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Icon(
            expired ? Icons.lock_outline : Icons.schedule,
            size: widget.compact ? 15 : 17,
            color: color,
          ),
          const SizedBox(width: 4),
          Text(
            text,
            style: TextStyle(
              color: color,
              fontSize: widget.compact ? 11 : 12,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      );
    },
  );
}

class _TreeMeasurementClock extends ValueNotifier<DateTime> {
  _TreeMeasurementClock() : super(DateTime.now().toUtc());

  Timer? _timer;

  @override
  void addListener(VoidCallback listener) {
    super.addListener(listener);
    _timer ??= Timer.periodic(const Duration(minutes: 1), (_) {
      value = DateTime.now().toUtc();
    });
  }

  @override
  void removeListener(VoidCallback listener) {
    super.removeListener(listener);
    if (!hasListeners) {
      _timer?.cancel();
      _timer = null;
    }
  }
}

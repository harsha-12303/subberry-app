import 'dart:async';

import 'package:flutter/widgets.dart';

class BusinessReportingClock with WidgetsBindingObserver {
  BusinessReportingClock(this.onRefresh) {
    WidgetsBinding.instance.addObserver(this);
  }

  static const indiaOffset = Duration(hours: 5, minutes: 30);
  final VoidCallback onRefresh;
  Timer? _timer;
  DateTime? _deadline;

  static DateTime indiaNow(DateTime now) => now.toUtc().add(indiaOffset);

  static DateTime indiaMidnight(int year, int month, [int day = 1]) =>
      DateTime.utc(year, month, day).subtract(indiaOffset);

  void schedule(DateTime now, Iterable<DateTime> changes) {
    final local = indiaNow(now);
    var next = indiaMidnight(local.year, local.month, local.day + 1);
    for (final change in changes) {
      if (change.isAfter(now) && change.isBefore(next)) next = change;
    }
    if (_deadline == next) return;
    _timer?.cancel();
    _deadline = next;
    _timer = Timer(next.difference(now), _refresh);
  }

  void _refresh() {
    _timer?.cancel();
    _deadline = null;
    onRefresh();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    if (state == AppLifecycleState.resumed) _refresh();
  }

  void dispose() {
    _timer?.cancel();
    WidgetsBinding.instance.removeObserver(this);
  }
}

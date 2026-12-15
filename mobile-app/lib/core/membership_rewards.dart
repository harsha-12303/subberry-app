class MembershipRewards {
  const MembershipRewards({
    required this.minimumBillPaise,
    required this.totalValueWeight,
    required this.annualSpendingTargetPaise,
  });

  static const maximumDiscount = 20;
  static const steps = 12;
  static const _indiaOffset = Duration(hours: 5, minutes: 30);
  static const maximumMinimumBillRupees = 5000;
  static const minimumTargetRupees = 1000;
  static const maximumTargetRupees = 120000;

  final int minimumBillPaise;
  final int totalValueWeight;
  final int annualSpendingTargetPaise;

  int get loyaltyWeight => 100 - totalValueWeight;

  static MembershipRewards? fromPlan(Map<String, dynamic> plan) {
    final terms = plan['rewardTerms'];
    final minimum = _wholeNumber(plan['minimumBillPaise']);
    if (terms is! Map ||
        terms['version'] != 1 ||
        minimum == null ||
        minimum < 0) {
      return null;
    }
    final weight = _wholeNumber(terms['totalValueWeight']);
    final target = _wholeNumber(terms['annualSpendingTargetPaise']);
    if (weight == null ||
        weight < 0 ||
        weight > 100 ||
        target == null ||
        target < minimumTargetRupees * 100 ||
        target > maximumTargetRupees * 100) {
      return null;
    }
    return MembershipRewards(
      minimumBillPaise: minimum,
      totalValueWeight: weight,
      annualSpendingTargetPaise: target,
    );
  }

  static int? _wholeNumber(Object? value) {
    if (value is! num ||
        !value.isFinite ||
        value.abs() > 9007199254740991 ||
        value != value.truncate()) {
      return null;
    }
    return value.toInt();
  }

  Map<String, int> toMap() => {
    'version': 1,
    'totalValueWeight': totalValueWeight,
    'annualSpendingTargetPaise': annualSpendingTargetPaise,
  };

  int checkpointThreshold(int step) =>
      (annualSpendingTargetPaise * step + steps - 1) ~/ steps;

  int spendingCheckpoint(int spendingPaise) =>
      (spendingPaise * steps ~/ annualSpendingTargetPaise).clamp(0, steps);

  double discount(int checkpoint, int loyaltyLevel) =>
      maximumDiscount *
      (checkpoint.clamp(0, steps) * totalValueWeight +
          loyaltyLevel.clamp(0, steps) * loyaltyWeight) /
      (100 * steps);

  static DateTime monthBoundary(
    DateTime start,
    int offset, {
    required bool calendarMonths,
  }) {
    start = start.toUtc();
    if (calendarMonths) {
      final first = start.add(_indiaOffset);
      return DateTime.utc(
        first.year,
        first.month + offset,
      ).subtract(_indiaOffset);
    }
    final lastDay = DateTime.utc(start.year, start.month + offset + 1, 0).day;
    return DateTime.utc(
      start.year,
      start.month + offset,
      start.day.clamp(1, lastDay),
      start.hour,
      start.minute,
      start.second,
      start.millisecond,
      start.microsecond,
    );
  }

  static int monthAt(
    DateTime start,
    DateTime now, {
    required bool calendarMonths,
  }) {
    if (now.isBefore(start)) return -1;
    if (calendarMonths) {
      final first = start.toUtc().add(_indiaOffset);
      final current = now.toUtc().add(_indiaOffset);
      return (current.year - first.year) * 12 + current.month - first.month;
    }
    for (var offset = 1; offset <= steps; offset++) {
      if (now.isBefore(monthBoundary(start, offset, calendarMonths: false))) {
        return offset - 1;
      }
    }
    return steps;
  }

  static int loyaltyAt(int month, int level, int lastVisitMonth) {
    final missedMonths = (month - lastVisitMonth - 1).clamp(0, steps);
    return (level - missedMonths).clamp(0, steps);
  }
}

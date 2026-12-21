import 'dart:math' as math;

import '../../core/membership_rewards.dart';
import 'customer_membership.dart';

const passportTierNames = ['Bronze', 'Silver', 'Gold', 'Platinum'];
const passportTierThresholds = [0.0, 5.0, 10.0, 15.0];

int passportDiscountTier(double discount) => passportTierThresholds
    .lastIndexWhere((threshold) => discount >= threshold)
    .clamp(0, passportTierNames.length - 1);

int passportTier(CustomerMembership membership, DateTime now) =>
    membership.plan.rewards == null
    ? membership.tierIndexAt(now) ??
          passportDiscountTier(membership.discountAt(now))
    : passportDiscountTier(membership.discountAt(now));

typedef PassportOpportunity = ({int spendPaise, int visits, double discount});

class CustomerPassportProgress {
  CustomerPassportProgress(this.membership, this.now, this.rewards);

  final CustomerMembership membership;
  final DateTime now;
  final MembershipRewards rewards;
  static const steps = MembershipRewards.steps;

  int get spending => membership.totalSpendingPaise;
  int get spendLevel => rewards.spendingCheckpoint(spending);
  int get loyaltyLevel => membership.loyaltyLevelAt(now);
  double get spendDiscount => rewards.discount(spendLevel, 0);
  double get loyaltyDiscount => rewards.discount(0, loyaltyLevel);
  double get discount => rewards.discount(spendLevel, loyaltyLevel);
  int get tier => passportDiscountTier(discount);

  int? get nextSpendLevel => spendLevel < steps ? spendLevel + 1 : null;
  int get remainingSpend => nextSpendLevel == null
      ? 0
      : rewards.checkpointThreshold(nextSpendLevel!) - spending;
  double get spendIntervalProgress {
    final nextLevel = nextSpendLevel;
    if (nextLevel == null) return 1;
    final previous = rewards.checkpointThreshold(spendLevel);
    final next = rewards.checkpointThreshold(nextLevel);
    return ((spending - previous) / (next - previous)).clamp(0.0, 1.0);
  }

  double get spendPosition =>
      spendLevel == steps ? 1 : (spendLevel + spendIntervalProgress) / steps;

  int? get month {
    final index = membership.loyaltyMonthAt(now);
    return index >= 0 && (membership.loyaltyCalendarMonths || index < steps)
        ? index
        : null;
  }

  bool get visitedThisMonth =>
      month != null && membership.lastLoyaltyVisitMonth == month;

  DateTime? get monthEnd {
    final index = month;
    final expiry = membership.expiry;
    if (index == null || expiry == null || !membership.isActiveAt(now)) {
      return null;
    }
    final boundary = membership.loyaltyMonthBoundary(index + 1);
    return boundary.isBefore(expiry) ? boundary : expiry;
  }

  DateTime? get nextEligibleVisit {
    final index = month;
    if (index == null || !membership.isActiveAt(now)) return null;
    if (!visitedThisMonth) return now;
    final end = monthEnd;
    return end != null && end.isBefore(membership.expiry!) ? end : null;
  }

  bool get willLoseLoyalty {
    final end = monthEnd;
    return end != null &&
        !visitedThisMonth &&
        loyaltyLevel > 0 &&
        end.isBefore(membership.expiry!);
  }

  int get remainingVisitWindows {
    final first = nextEligibleVisit;
    if (first == null) return 0;
    final firstMonth = membership.loyaltyMonthAt(first);
    final lastMonth = membership.loyaltyMonthAt(
      membership.expiry!.subtract(const Duration(microseconds: 1)),
    );
    final lastVisitMonth = membership.loyaltyCalendarMonths
        ? lastMonth
        : math.min(lastMonth, steps - 1);
    return lastVisitMonth - firstMonth + 1;
  }

  double get goalDiscount => tier == passportTierNames.length - 1
      ? MembershipRewards.maximumDiscount.toDouble()
      : passportTierThresholds[tier + 1];

  PassportOpportunity? get opportunity {
    if (!membership.isActiveAt(now) ||
        month == null ||
        discount >= goalDiscount) {
      return null;
    }
    final lastLevel = (loyaltyLevel + remainingVisitWindows).clamp(0, steps);
    PassportOpportunity? best;
    int? fewestSteps;
    var fewestStepsOnOneTrack = steps;
    // Compare attainable combinations using the same discount formula as billing.
    // For equally short paths, prefer the one that uses both reward tracks
    // more evenly. The earlier visit count wins if both are equally balanced.
    for (var loyalty = loyaltyLevel; loyalty <= lastLevel; loyalty++) {
      for (var spend = spendLevel; spend <= steps; spend++) {
        final potential = rewards.discount(spend, loyalty);
        if (potential < goalDiscount) continue;
        final addedSpend = spend - spendLevel;
        final addedVisits = loyalty - loyaltyLevel;
        final newSteps = addedSpend + addedVisits;
        final stepsOnOneTrack = math.max(addedSpend, addedVisits);
        if (fewestSteps == null ||
            newSteps < fewestSteps ||
            (newSteps == fewestSteps &&
                stepsOnOneTrack < fewestStepsOnOneTrack)) {
          fewestSteps = newSteps;
          fewestStepsOnOneTrack = stepsOnOneTrack;
          best = (
            spendPaise: (rewards.checkpointThreshold(spend) - spending).clamp(
              0,
              rewards.annualSpendingTargetPaise,
            ),
            visits: addedVisits,
            discount: potential,
          );
        }
        break;
      }
    }
    return best;
  }
}

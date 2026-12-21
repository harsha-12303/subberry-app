import 'customer_membership.dart';
import 'customer_passport_progress.dart';

typedef CustomerDiscountGoal = ({
  int spendPaise,
  int visits,
  double discount,
  DateTime? availableAt,
});

CustomerDiscountGoal? nextCustomerDiscount(
  CustomerMembership membership,
  DateTime now,
) {
  if (!membership.isActiveAt(now)) return null;

  final plan = membership.plan;
  final current = membership.discountAt(now);
  if (plan.rewards case final rewards?) {
    final progress = CustomerPassportProgress(membership, now, rewards);
    final spendLevel = progress.nextSpendLevel;
    if (spendLevel != null) {
      final discount = rewards.discount(spendLevel, progress.loyaltyLevel);
      if (discount > current) {
        return (
          spendPaise: progress.remainingSpend,
          visits: 0,
          discount: discount,
          availableAt: null,
        );
      }
    }
    final nextVisit = progress.nextEligibleVisit;
    final discount = rewards.discount(
      progress.spendLevel,
      progress.loyaltyLevel + 1,
    );
    if (nextVisit != null && discount > current) {
      return (
        spendPaise: 0,
        visits: 1,
        discount: discount,
        availableAt: nextVisit,
      );
    }
    return null;
  }

  final thresholds = membership.loyaltyThresholds;
  if (thresholds != null) {
    final progress = membership.loyaltyProgressAt(now);
    if (progress == null) return null;
    for (var tier = 1; tier < thresholds.length; tier++) {
      final discount =
          (plan.startingDiscount +
                  (plan.maximumDiscount - plan.startingDiscount) * tier / 3)
              .roundToDouble();
      if (thresholds[tier] > progress && discount > current) {
        return (
          spendPaise: 0,
          visits: thresholds[tier] - progress,
          discount: discount,
          availableAt: null,
        );
      }
    }
    return null;
  }

  final purchases = plan.qualifyingPurchases;
  final increase = plan.discountIncrease;
  if (purchases == null ||
      purchases <= 0 ||
      increase == null ||
      increase <= 0 ||
      current >= plan.maximumDiscount) {
    return null;
  }
  return (
    spendPaise: 0,
    visits: purchases - membership.completedVisits % purchases,
    discount: (current + increase)
        .clamp(current, plan.maximumDiscount)
        .toDouble(),
    availableAt: null,
  );
}

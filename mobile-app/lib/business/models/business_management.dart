import 'package:cloud_firestore/cloud_firestore.dart';

import '../../core/membership_rewards.dart';

bool belongsToMembershipTier(Map<String, dynamic>? data, String tier) =>
    (data?['currentTier'] ?? data?['tier'])?.toString().trim().toLowerCase() ==
    tier.trim().toLowerCase();

enum SubscriptionStatus {
  active,
  pastDue,
  pending,
  expired,
  cancelled,
  unknown,
}

extension SubscriptionStatusLabel on SubscriptionStatus {
  String get label => switch (this) {
    SubscriptionStatus.active => 'Active',
    SubscriptionStatus.pastDue => 'Past due',
    SubscriptionStatus.pending => 'Pending',
    SubscriptionStatus.expired => 'Expired',
    SubscriptionStatus.cancelled => 'Cancelled',
    SubscriptionStatus.unknown => 'Unknown',
  };
}

int? _optionalBusinessAmountInr(Object? value, {bool paise = false}) {
  if (value is! num || !value.isFinite) return null;
  return (paise ? value / 100 : value).round();
}

class BusinessSubscription {
  const BusinessSubscription({
    required this.id,
    required this.customer,
    required this.business,
    required this.plan,
    required this.price,
    required this.billingPeriod,
    required this.startDate,
    required this.renewalDate,
    required this.status,
    this.cancellationDate,
  });

  final String id;
  final String customer;
  final String business;
  final String plan;
  final int price;
  final String billingPeriod;
  final DateTime startDate;
  final DateTime renewalDate;
  final SubscriptionStatus status;
  final DateTime? cancellationDate;

  static bool isVerifiedRecord(Map<String, dynamic> data) =>
      data['source'] == 'subberry_customer_membership' ||
      data['paymentVerificationStatus'] == 'verified';

  SubscriptionStatus statusAt(DateTime time) =>
      status == SubscriptionStatus.active &&
          renewalDate.millisecondsSinceEpoch > 0 &&
          !renewalDate.isAfter(time)
      ? SubscriptionStatus.expired
      : status;

  factory BusinessSubscription.fromFirestore({
    required String id,
    required Map<String, dynamic> data,
  }) {
    final period = _businessString(data['billingPeriod'], 'Monthly');
    final startedAt = _businessDate(
      data['startedAt'] ?? data['subscriptionDate'] ?? data['createdAt'],
    );
    final renewalAt = _businessDate(
      data['expiresAt'] ??
          data['expiryDate'] ??
          data['renewalAt'] ??
          data['renewalDate'],
    );
    final refunded =
        data['refunded'] == true ||
        _subscriptionStatus(data['paymentStatus']) ==
            SubscriptionStatus.cancelled ||
        const {
          'refunded',
          'complete',
          'completed',
        }.contains(data['refundStatus']?.toString().trim().toLowerCase());
    return BusinessSubscription(
      id: id,
      customer: _businessString(
        data['customerName'] ?? data['displayName'] ?? data['customerId'],
        'Customer',
      ),
      business: _businessString(
        data['businessName'] ?? data['businessId'],
        'Business',
      ),
      plan: _businessString(data['planName'] ?? data['planId'], 'Membership'),
      price: _businessAmountInr(
        data['amountPaise'] ?? data['amount'],
        paise: data['amountPaise'] != null,
      ),
      billingPeriod: period,
      startDate: startedAt ?? DateTime.fromMillisecondsSinceEpoch(0),
      renewalDate: renewalAt ?? DateTime.fromMillisecondsSinceEpoch(0),
      status: refunded
          ? SubscriptionStatus.cancelled
          : _subscriptionStatus(data['subscriptionStatus'] ?? data['status']),
      cancellationDate: _businessDate(
        data['cancelledAt'] ?? data['cancellationDate'] ?? data['refundedAt'],
      ),
    );
  }

  BusinessSubscription copyWith({
    SubscriptionStatus? status,
    DateTime? renewalDate,
    DateTime? cancellationDate,
    bool clearCancellationDate = false,
  }) => BusinessSubscription(
    id: id,
    customer: customer,
    business: business,
    plan: plan,
    price: price,
    billingPeriod: billingPeriod,
    startDate: startDate,
    renewalDate: renewalDate ?? this.renewalDate,
    status: status ?? this.status,
    cancellationDate: clearCancellationDate
        ? null
        : cancellationDate ?? this.cancellationDate,
  );
}

const purchaseMembershipPlanType = 'purchaseMembership';
const purchaseMembershipPricePaise = 0;

typedef PurchaseMembershipRequirements = ({
  num discountPercent,
  int minimumPurchases,
  int maximumPurchases,
});

enum MembershipDurationUnit { days, months, years }

enum MembershipExpiryRule {
  expire('Expire at the end of validity'),
  renewalGracePeriod('Allow a 7-day renewal grace period');

  const MembershipExpiryRule(this.label);
  final String label;
}

enum LevelUpFailureRule {
  returnToPreviousLevel('Reset to Previous Level'),
  keepProgress('Keep level-up progress');

  const LevelUpFailureRule(this.label);
  final String label;
}

typedef MembershipDuration = ({int value, MembershipDurationUnit unit});

typedef MembershipLevelUpTerms = ({
  int basePricePaise,
  MembershipDuration validity,
  int minimumPurchases,
  MembershipDuration levelUpPeriod,
  int minimumBillPaise,
  MembershipExpiryRule? expiryRule,
  LevelUpFailureRule? failureRule,
});

/// The customer-facing discount rules for a purchase membership.
///
/// These are kept separate from [MembershipLevelUpTerms] so memberships made
/// with the older level-up flow continue to load unchanged.
typedef MembershipDiscountTerms = ({
  int basePricePaise,
  MembershipDuration validity,
  int minimumBillPaise,
  num startingDiscountPercent,
  num maximumDiscountPercent,
  num discountIncreasePercent,
  int qualifyingPurchasesPerIncrease,
  int inactivityPeriodDays,
  num discountDecreasePercent,
  int silverVisits,
  int goldVisits,
  int platinumVisits,
});

/// Returns each customer's best count in a rolling window of verified purchases.
Map<String, int> membershipLevelUpPurchaseCounts({
  required String businessId,
  required MembershipLevelUpTerms terms,
  required Map<String, Map<String, dynamic>> transactions,
}) {
  final target = terms.minimumPurchases;
  if (target < 1) return const {};

  const paid = {
    'captured',
    'completed',
    'paid',
    'success',
    'successful',
    'succeeded',
  };
  const refunded = {
    'complete',
    'completed',
    'refunded',
    'success',
    'successful',
    'succeeded',
  };
  final purchases = <String, Map<String, DateTime>>{};
  final refundedPayments = <String, Set<String>>{};

  for (final entry in transactions.entries) {
    final data = entry.value;
    final customer = data['customerId'];
    if (data['businessId'] != businessId ||
        customer is! String ||
        customer.trim().isEmpty ||
        (data['currency'] != null && data['currency'] != 'INR') ||
        data['type'] == 'merchant_subscription' ||
        data['type'] == 'basic_membership') {
      continue;
    }

    final paymentId = _businessString(
      data['razorpayPaymentId'],
      _businessString(data['paymentId'], entry.key),
    );
    final status = data['status']?.toString().trim().toLowerCase();
    final refunds = data['refunds'];
    if (status == 'refunded' ||
        status == 'partially_refunded' ||
        _businessNumber(data['amountRefundedPaise']) > 0 ||
        _businessNumber(data['refundedAmountPaise']) > 0 ||
        _businessNumber(data['amount_refunded']) > 0 ||
        (refunds is Iterable &&
            refunds.whereType<Map>().any(
              (refund) =>
                  refunded.contains(refund['status']?.toString().toLowerCase()),
            ))) {
      (refundedPayments[customer] ??= {}).add(paymentId);
      continue;
    }
    if (data['paymentVerificationStatus'] != 'verified' ||
        !paid.contains(status)) {
      continue;
    }

    final customerPurchases = purchases[customer] ??= {};
    final paise = data['finalAmountPaise'] ?? data['amountPaise'];
    final rupees =
        data['finalAmountInr'] ?? data['amountInr'] ?? data['amount'];
    final amount = paise is num
        ? paise
        : rupees is num
        ? rupees * 100
        : null;
    final date = _businessDate(
      data['paidAt'] ?? data['transactionAt'] ?? data['createdAt'],
    );
    if (amount == null ||
        !amount.isFinite ||
        amount <= 0 ||
        amount < terms.minimumBillPaise ||
        date == null) {
      continue;
    }
    final existing = customerPurchases[paymentId];
    if (existing == null || date.isBefore(existing)) {
      customerPurchases[paymentId] = date.toUtc();
    }
  }

  return purchases.map((customer, payments) {
    final dates = [
      for (final entry in payments.entries)
        if (refundedPayments[customer]?.contains(entry.key) != true)
          entry.value,
    ]..sort();
    var first = 0;
    var best = 0;
    for (var last = 0; last < dates.length; last++) {
      while (first < last &&
          !_withinMembershipPeriod(
            dates[first],
            dates[last],
            terms.levelUpPeriod,
          )) {
        first++;
      }
      final count = last - first + 1;
      if (count >= target) {
        return MapEntry(customer, target);
      }
      if (count > best) best = count;
    }
    return MapEntry(customer, best);
  });
}

bool _withinMembershipPeriod(
  DateTime start,
  DateTime end,
  MembershipDuration period,
) {
  if (period.unit == MembershipDurationUnit.days) {
    final elapsed = end.difference(start);
    return elapsed.inDays < period.value ||
        (elapsed.inDays == period.value &&
            elapsed.inMicroseconds % Duration.microsecondsPerDay == 0);
  }
  final months = period.unit == MembershipDurationUnit.years
      ? period.value * 12
      : period.value;
  final elapsedMonths = (end.year - start.year) * 12 + end.month - start.month;
  if (elapsedMonths != months) return elapsedMonths < months;
  final lastDay = DateTime.utc(end.year, end.month + 1, 0).day;
  final deadline = DateTime.utc(
    end.year,
    end.month,
    start.day < lastDay ? start.day : lastDay,
    start.hour,
    start.minute,
    start.second,
    start.millisecond,
    start.microsecond,
  );
  return !end.isAfter(deadline);
}

T? _enumByName<T extends Enum>(List<T> values, Object? name) =>
    values.where((value) => value.name == name).firstOrNull;

MembershipDuration? _membershipDuration(
  Object? data,
  Object? legacyValue,
  MembershipDurationUnit legacyUnit,
) {
  if (data == null && legacyValue is int) {
    return (value: legacyValue, unit: legacyUnit);
  }
  if (data case {'value': int value, 'unit': final unitName}) {
    final unit = _enumByName(MembershipDurationUnit.values, unitName);
    if (unit != null) return (value: value, unit: unit);
  }
  return null;
}

MembershipLevelUpTerms? _readLevelUpTerms(Map<String, dynamic> data) {
  if (data case {
    'planType': purchaseMembershipPlanType,
    'basePricePaise': int basePrice,
    'minimumPurchases': int minimum,
    'minimumBillPaise': int minimumBill,
  }) {
    final validity = _membershipDuration(
      data['validity'],
      data['validityYears'],
      MembershipDurationUnit.years,
    );
    final period = _membershipDuration(
      data['levelUpPeriod'],
      data['levelUpPeriodDays'],
      MembershipDurationUnit.days,
    );
    if (validity == null || period == null) return null;
    return (
      basePricePaise: basePrice,
      validity: validity,
      minimumPurchases: minimum,
      levelUpPeriod: period,
      minimumBillPaise: minimumBill,
      expiryRule: _enumByName(MembershipExpiryRule.values, data['expiryRule']),
      failureRule: data['failureRule'] == 'resetProgress'
          ? LevelUpFailureRule.returnToPreviousLevel
          : _enumByName(LevelUpFailureRule.values, data['failureRule']),
    );
  }
  return null;
}

MembershipDiscountTerms? _readMembershipDiscountTerms(
  Map<String, dynamic> data,
) {
  if (data case {
    'planType': purchaseMembershipPlanType,
    'basePricePaise': int basePrice,
    'minimumBillPaise': int minimumBill,
    'startingDiscountPercent': num startingDiscount,
    'maximumDiscountPercent': num maximumDiscount,
    'inactivityPeriodDays': int inactivityPeriod,
  }) {
    final validity = _membershipDuration(
      data['validity'],
      data['validityYears'],
      MembershipDurationUnit.years,
    );
    if (validity == null) return null;
    return (
      basePricePaise: basePrice,
      validity: validity,
      minimumBillPaise: minimumBill,
      startingDiscountPercent: startingDiscount,
      maximumDiscountPercent: maximumDiscount,
      discountIncreasePercent: (data['discountIncreasePercent'] as num?) ?? 0,
      qualifyingPurchasesPerIncrease:
          (data['qualifyingPurchasesPerIncrease'] as int?) ?? 1,
      inactivityPeriodDays: inactivityPeriod,
      discountDecreasePercent: (data['discountDecreasePercent'] as num?) ?? 0,
      silverVisits: (data['tierVisits'] as Map?)?['silver'] as int? ?? 5,
      goldVisits: (data['tierVisits'] as Map?)?['gold'] as int? ?? 5,
      platinumVisits: (data['tierVisits'] as Map?)?['platinum'] as int? ?? 10,
    );
  }
  return null;
}

class BusinessMembershipPlan {
  const BusinessMembershipPlan({
    this.id = '',
    required this.name,
    required this.price,
    required this.billingPeriod,
    required this.duration,
    required this.enabled,
    this.description = '',
    this.benefits = const [],
    this.branches = const [],
    this.purchaseRequirements,
    this.levelUpTerms,
    this.discountTerms,
    this.rewards,
  });

  final String id;
  final String name;
  final int price;
  final String billingPeriod;
  final String duration;
  final bool enabled;
  final String description;
  final List<String> benefits;
  final List<String> branches;
  final PurchaseMembershipRequirements? purchaseRequirements;
  final MembershipLevelUpTerms? levelUpTerms;
  final MembershipDiscountTerms? discountTerms;
  final MembershipRewards? rewards;

  bool get isPurchaseMembership =>
      purchaseRequirements != null ||
      levelUpTerms != null ||
      discountTerms != null ||
      rewards != null;

  const BusinessMembershipPlan.purchaseMembership({
    this.id = '',
    required this.name,
    required this.enabled,
    this.purchaseRequirements,
    this.levelUpTerms,
    this.discountTerms,
    this.rewards,
    this.description = '',
    required this.branches,
  }) : assert(
         purchaseRequirements != null ||
             levelUpTerms != null ||
             discountTerms != null ||
             rewards != null,
       ),
       price = 0,
       billingPeriod = '',
       duration = '',
       benefits = const [];

  factory BusinessMembershipPlan.fromFirestore({
    required String id,
    required Map<String, dynamic> data,
  }) => BusinessMembershipPlan(
    id: id,
    name: _businessString(data['name'], 'Membership plan'),
    price: _businessAmountInr(
      data['pricePaise'] ?? data['price'],
      paise: data['pricePaise'] != null,
    ),
    billingPeriod: _businessString(data['billingPeriod'], 'Monthly'),
    duration: _businessString(data['duration'], 'Not specified'),
    enabled: data['enabled'] == true,
    description: _businessString(data['description'], ''),
    benefits: _businessStringList(data['benefits']),
    branches: _businessStringList(data['branches']),
    purchaseRequirements: switch (data) {
      {
        'planType': purchaseMembershipPlanType,
        'discountPercent': num discount,
        'minimumPurchases': int minimum,
        'maximumPurchases': int maximum,
      } =>
        (
          discountPercent: discount,
          minimumPurchases: minimum,
          maximumPurchases: maximum,
        ),
      _ => null,
    },
    levelUpTerms: _readLevelUpTerms(data),
    discountTerms: _readMembershipDiscountTerms(data),
    rewards: MembershipRewards.fromPlan(data),
  );

  Map<String, Object> toFirestore() => {
    'name': name,
    'description': description,
    'branches': branches,
    'enabled': enabled,
    if (rewards case final terms?) ...{
      'planType': purchaseMembershipPlanType,
      'basePricePaise': 0,
      'validity': {'value': 1, 'unit': 'years'},
      'minimumBillPaise': terms.minimumBillPaise,
      'startingDiscountPercent': 0,
      'maximumDiscountPercent': MembershipRewards.maximumDiscount,
      'rewardTerms': terms.toMap(),
    } else if (discountTerms case final terms?) ...{
      'planType': purchaseMembershipPlanType,
      'basePricePaise': terms.basePricePaise,
      'validity': {
        'value': terms.validity.value,
        'unit': terms.validity.unit.name,
      },
      'minimumBillPaise': terms.minimumBillPaise,
      'startingDiscountPercent': terms.startingDiscountPercent,
      'maximumDiscountPercent': terms.maximumDiscountPercent,
      'inactivityPeriodDays': terms.inactivityPeriodDays,
      'tierVisits': {
        'silver': terms.silverVisits,
        'gold': terms.goldVisits,
        'platinum': terms.platinumVisits,
      },
    } else if (levelUpTerms case final terms?) ...{
      'planType': purchaseMembershipPlanType,
      'basePricePaise': terms.basePricePaise,
      'validity': {
        'value': terms.validity.value,
        'unit': terms.validity.unit.name,
      },
      'minimumPurchases': terms.minimumPurchases,
      'levelUpPeriod': {
        'value': terms.levelUpPeriod.value,
        'unit': terms.levelUpPeriod.unit.name,
      },
      'minimumBillPaise': terms.minimumBillPaise,
      'expiryRule': ?terms.expiryRule?.name,
      'failureRule': ?terms.failureRule?.name,
    } else if (purchaseRequirements case final requirements?) ...{
      'planType': purchaseMembershipPlanType,
      'discountPercent': requirements.discountPercent,
      'minimumPurchases': requirements.minimumPurchases,
      'maximumPurchases': requirements.maximumPurchases,
    } else ...{
      'pricePaise': price * 100,
      'currency': 'INR',
      'billingPeriod': billingPeriod,
      'duration': duration,
      'benefits': benefits,
    },
  };

  BusinessMembershipPlan copyWith({
    String? id,
    String? name,
    int? price,
    String? billingPeriod,
    String? duration,
    bool? enabled,
    String? description,
    List<String>? benefits,
    List<String>? branches,
  }) => BusinessMembershipPlan(
    id: id ?? this.id,
    name: name ?? this.name,
    price: price ?? this.price,
    billingPeriod: billingPeriod ?? this.billingPeriod,
    duration: duration ?? this.duration,
    enabled: enabled ?? this.enabled,
    description: description ?? this.description,
    benefits: benefits ?? this.benefits,
    branches: branches ?? this.branches,
    purchaseRequirements: purchaseRequirements,
    levelUpTerms: levelUpTerms,
    discountTerms: discountTerms,
    rewards: rewards,
  );
}

enum TransactionStatus {
  successful,
  pending,
  failed,
  partiallyRefunded,
  refunded,
  unknown,
}

extension TransactionStatusLabel on TransactionStatus {
  String get label => switch (this) {
    TransactionStatus.successful => 'Successful',
    TransactionStatus.pending => 'Pending',
    TransactionStatus.failed => 'Failed',
    TransactionStatus.partiallyRefunded => 'Partially refunded',
    TransactionStatus.refunded => 'Refunded',
    TransactionStatus.unknown => 'Unknown',
  };
}

class RefundRecord {
  const RefundRecord({
    required this.amount,
    required this.date,
    required this.status,
    required this.reason,
    this.amountPaise,
  });

  final int amount;
  final int? amountPaise;
  final DateTime date;
  final String status;
  final String reason;
}

class BusinessTransaction {
  const BusinessTransaction({
    required this.id,
    required this.customer,
    required this.business,
    required this.billAmount,
    required this.discount,
    required this.amount,
    required this.paymentMethod,
    required this.date,
    required this.status,
    this.discountPaise,
    this.paidPaise,
    this.refundedPaise,
    this.billAmountPaise,
    this.qualifyingSpend,
    this.purchaseItems = const [],
    this.refunds = const [],
  });

  final String id;
  final String customer;
  final String business;
  final int billAmount;
  final int discount;
  final int? discountPaise;
  final int? paidPaise;
  final int? refundedPaise;
  final int? billAmountPaise;
  final int amount;
  final String paymentMethod;
  final DateTime date;
  final TransactionStatus status;
  final int? qualifyingSpend;
  final List<String> purchaseItems;
  final List<RefundRecord> refunds;

  int get retainedDiscountPaise => switch (status) {
    TransactionStatus.successful => discountPaise ?? discount * 100,
    TransactionStatus.partiallyRefunded => discountPaise ?? 0,
    _ => 0,
  };

  int get grossBillPaise => billAmountPaise ?? billAmount * 100;

  int get netRevenuePaise {
    if (status == TransactionStatus.refunded) return 0;
    if (status != TransactionStatus.successful &&
        status != TransactionStatus.partiallyRefunded) {
      return 0;
    }
    if (status == TransactionStatus.partiallyRefunded &&
        refunds.isEmpty &&
        refundedPaise == null) {
      return 0;
    }
    final paid = paidPaise ?? amount * 100;
    final refunded =
        refundedPaise ??
        refunds
            .where(_isCompletedRefund)
            .fold<int>(
              0,
              (total, refund) =>
                  total + (refund.amountPaise ?? refund.amount * 100),
            );
    return (paid - refunded).clamp(0, paid);
  }

  int revenuePaiseDuring(DateTime start, DateTime endExclusive) {
    final hasCompletedRefund = refunds.any(_isCompletedRefund);
    final canIncludeOriginalPayment =
        status == TransactionStatus.successful ||
        status == TransactionStatus.partiallyRefunded ||
        (status == TransactionStatus.refunded && hasCompletedRefund);
    final paid =
        canIncludeOriginalPayment &&
            !date.isBefore(start) &&
            date.isBefore(endExclusive)
        ? paidPaise ?? amount * 100
        : 0;
    final refundedDuringPeriod = refunds
        .where(
          (refund) =>
              _isCompletedRefund(refund) &&
              !refund.date.isBefore(start) &&
              refund.date.isBefore(endExclusive),
        )
        .fold<int>(
          0,
          (total, refund) =>
              total + (refund.amountPaise ?? refund.amount * 100),
        );
    return paid - refundedDuringPeriod;
  }

  factory BusinessTransaction.fromFirestore({
    required String id,
    required Map<String, dynamic> data,
  }) {
    final paidPaise = _businessPaise(
      data['finalAmountPaise'] ?? data['amountPaise'],
      data['finalAmountInr'] ?? data['amountInr'] ?? data['amount'],
    );
    final refundedPaise = _businessPaise(
      data['amountRefundedPaise'] ?? data['refundedAmountPaise'],
      null,
    );
    final billPaise = _businessPaise(
      data['billAmountPaise'],
      data['billAmountInr'],
    );
    final amount = _businessAmountInr(
      data['finalAmountPaise'] ??
          data['amountPaise'] ??
          data['finalAmountInr'] ??
          data['amountInr'] ??
          data['amount'],
      paise: data['finalAmountPaise'] != null || data['amountPaise'] != null,
    );
    final discount = _businessAmountInr(
      data['discountPaise'] ?? data['discountAmountInr'],
      paise: data['discountPaise'] != null,
    );
    final rawRefunds = data['refunds'];
    final refunds = rawRefunds is Iterable
        ? rawRefunds
              .whereType<Map>()
              .map(
                (refund) => RefundRecord(
                  amount: _businessAmountInr(
                    refund['amountPaise'] ?? refund['amount'],
                    paise: refund['amountPaise'] != null,
                  ),
                  amountPaise: _businessPaise(
                    refund['amountPaise'],
                    refund['amount'],
                  ),
                  date:
                      _businessDate(refund['createdAt'] ?? refund['date']) ??
                      DateTime.fromMillisecondsSinceEpoch(0),
                  status: _businessString(refund['status'], 'Unknown'),
                  reason: _businessString(refund['reason'], 'Not provided'),
                ),
              )
              .toList()
        : <RefundRecord>[];
    if (refunds.isEmpty && refundedPaise != null && refundedPaise > 0) {
      final refundDate = _businessDate(data['refundedAt']);
      if (refundDate != null) {
        refunds.add(
          RefundRecord(
            amount: (refundedPaise / 100).round(),
            amountPaise: refundedPaise,
            date: refundDate,
            status: 'completed',
            reason: 'Not provided',
          ),
        );
      }
    }
    return BusinessTransaction(
      id: id,
      customer: _businessString(
        data['customerName'] ?? data['displayName'] ?? data['customerId'],
        'Customer',
      ),
      business: _businessString(
        data['businessName'] ?? data['businessId'],
        'Business',
      ),
      billAmount:
          _optionalBusinessAmountInr(
            data['billAmountPaise'] ?? data['billAmountInr'],
            paise: data['billAmountPaise'] != null,
          ) ??
          amount + discount,
      discount: discount,
      discountPaise: data['discountPaise'] is int
          ? data['discountPaise'] as int
          : null,
      paidPaise: paidPaise,
      refundedPaise: refundedPaise,
      billAmountPaise:
          billPaise ??
          (paidPaise == null
              ? null
              : paidPaise +
                    (_businessPaise(
                          data['discountPaise'],
                          data['discountAmountInr'],
                        ) ??
                        0)),
      amount: amount,
      qualifyingSpend: _optionalBusinessAmountInr(
        data['qualifyingSpendPaise'] ?? data['qualifyingSpendInr'],
        paise: data['qualifyingSpendPaise'] != null,
      ),
      paymentMethod: _businessString(data['paymentMethod'], 'Not recorded'),
      date:
          _businessDate(data['createdAt'] ?? data['transactionAt']) ??
          DateTime.fromMillisecondsSinceEpoch(0),
      status: _transactionStatus(data['paymentStatus'] ?? data['status']),
      purchaseItems: _businessStringList(
        data['purchaseItems'] ?? data['productNames'],
      ),
      refunds: refunds,
    );
  }

  BusinessTransaction copyWith({
    TransactionStatus? status,
    List<RefundRecord>? refunds,
  }) => BusinessTransaction(
    id: id,
    customer: customer,
    business: business,
    billAmount: billAmount,
    discount: discount,
    discountPaise: discountPaise,
    paidPaise: paidPaise,
    refundedPaise: refundedPaise,
    billAmountPaise: billAmountPaise,
    amount: amount,
    qualifyingSpend: qualifyingSpend,
    paymentMethod: paymentMethod,
    date: date,
    status: status ?? this.status,
    purchaseItems: purchaseItems,
    refunds: refunds ?? this.refunds,
  );
}

int? _businessPaise(Object? paise, Object? rupees) => switch ((paise, rupees)) {
  (final num value, _) when value.isFinite && value >= 0 => value.round(),
  (_, final num value) when value.isFinite && value >= 0 =>
    (value * 100).round(),
  _ => null,
};

bool _isCompletedRefund(RefundRecord refund) => const {
  'complete',
  'completed',
  'refunded',
  'success',
  'successful',
  'succeeded',
}.contains(refund.status.toLowerCase());

class LoyaltyTier {
  const LoyaltyTier({
    required this.name,
    required this.description,
    required this.minimumSpend,
    required this.discountPercent,
  });

  final String name;
  final String description;
  final int minimumSpend;
  final int discountPercent;

  LoyaltyTier copyWith({
    String? name,
    String? description,
    int? minimumSpend,
    int? discountPercent,
  }) => LoyaltyTier(
    name: name ?? this.name,
    description: description ?? this.description,
    minimumSpend: minimumSpend ?? this.minimumSpend,
    discountPercent: discountPercent ?? this.discountPercent,
  );
}

class LoyaltyMember {
  const LoyaltyMember({
    required this.name,
    required this.currentTier,
    required this.highestTier,
    required this.spend,
    required this.nextTierSpend,
  });

  final String name;
  final String currentTier;
  final String highestTier;
  final int spend;
  final int nextTierSpend;

  double get progress =>
      nextTierSpend <= 0 ? 0 : (spend / nextTierSpend).clamp(0, 1).toDouble();
}

enum DiscountStatus { active, scheduled, expired, inactive }

extension DiscountStatusLabel on DiscountStatus {
  String get label => switch (this) {
    DiscountStatus.active => 'Active',
    DiscountStatus.scheduled => 'Scheduled',
    DiscountStatus.expired => 'Expired',
    DiscountStatus.inactive => 'Inactive',
  };
}

class BusinessDiscount {
  const BusinessDiscount({
    this.id = '',
    required this.name,
    required this.description,
    required this.isPercentage,
    required this.value,
    required this.tiers,
    required this.products,
    required this.branches,
    required this.startsOn,
    required this.endsOn,
    required this.usageLimit,
    required this.redemptions,
    required this.minimumPurchase,
    required this.status,
  });

  final String id;
  final String name;
  final String description;
  final bool isPercentage;
  final double value;
  final List<String> tiers;
  final List<String> products;
  final List<String> branches;
  final DateTime startsOn;
  final DateTime endsOn;
  final int usageLimit;
  final int redemptions;
  final int minimumPurchase;
  final DiscountStatus status;

  factory BusinessDiscount.fromFirestore({
    required String id,
    required Map<String, dynamic> data,
  }) {
    final startsOn = _businessDate(data['startsAt']) ?? DateTime.now();
    final endsOn = _businessDate(data['endsAt']) ?? startsOn;
    final rawStatus = _businessString(data['status'], 'inactive').toLowerCase();
    final status = switch (rawStatus) {
      'active' => DiscountStatus.active,
      'scheduled' => DiscountStatus.scheduled,
      'expired' => DiscountStatus.expired,
      _ => DiscountStatus.inactive,
    };
    return BusinessDiscount(
      id: id,
      name: _businessString(data['name'], 'Discount'),
      description: _businessString(data['description'], ''),
      isPercentage: data['isPercentage'] == true,
      value: data['value'] is num ? (data['value'] as num).toDouble() : 0,
      tiers: _businessStringList(data['tiers']),
      products: _businessStringList(data['products']),
      branches: _businessStringList(data['branches']),
      startsOn: startsOn,
      endsOn: endsOn,
      usageLimit: _businessNumber(data['usageLimit']),
      redemptions: _businessNumber(data['redemptions']),
      minimumPurchase: _businessNumber(data['minimumPurchaseInr']),
      status: status,
    );
  }

  BusinessDiscount copyWith({
    String? id,
    String? name,
    String? description,
    bool? isPercentage,
    double? value,
    List<String>? tiers,
    List<String>? products,
    List<String>? branches,
    DateTime? startsOn,
    DateTime? endsOn,
    int? usageLimit,
    int? redemptions,
    int? minimumPurchase,
    DiscountStatus? status,
  }) => BusinessDiscount(
    id: id ?? this.id,
    name: name ?? this.name,
    description: description ?? this.description,
    isPercentage: isPercentage ?? this.isPercentage,
    value: value ?? this.value,
    tiers: tiers ?? this.tiers,
    products: products ?? this.products,
    branches: branches ?? this.branches,
    startsOn: startsOn ?? this.startsOn,
    endsOn: endsOn ?? this.endsOn,
    usageLimit: usageLimit ?? this.usageLimit,
    redemptions: redemptions ?? this.redemptions,
    minimumPurchase: minimumPurchase ?? this.minimumPurchase,
    status: status ?? this.status,
  );
}

String _businessString(Object? value, String fallback) =>
    value is String && value.trim().isNotEmpty ? value.trim() : fallback;

int _businessAmountInr(Object? value, {bool paise = false}) {
  if (value is! num || !value.isFinite) return 0;
  final amount = paise ? value / 100 : value;
  return amount.round();
}

int _businessNumber(Object? value) =>
    value is num && value.isFinite ? value.round() : 0;

DateTime? _businessDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String string => DateTime.tryParse(string),
  _ => null,
};

List<String> _businessStringList(Object? value) => value is Iterable
    ? value
          .whereType<String>()
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(growable: false)
    : const [];

SubscriptionStatus _subscriptionStatus(Object? value) {
  final normalized = value?.toString().trim().toLowerCase().replaceAll(
    '-',
    '_',
  );
  return switch (normalized) {
    'active' => SubscriptionStatus.active,
    'past_due' || 'past due' => SubscriptionStatus.pastDue,
    'pending' || 'payment_pending' => SubscriptionStatus.pending,
    'expired' => SubscriptionStatus.expired,
    'cancelled' || 'canceled' || 'refunded' => SubscriptionStatus.cancelled,
    _ => SubscriptionStatus.unknown,
  };
}

TransactionStatus _transactionStatus(Object? value) {
  final normalized = value?.toString().toLowerCase().replaceAll('-', '_');
  return switch (normalized) {
    'success' ||
    'successful' ||
    'captured' ||
    'completed' ||
    'paid' ||
    'succeeded' => TransactionStatus.successful,
    'pending' || 'authorized' => TransactionStatus.pending,
    'failed' || 'cancelled' || 'canceled' => TransactionStatus.failed,
    'partially_refunded' => TransactionStatus.partiallyRefunded,
    'refunded' => TransactionStatus.refunded,
    _ => TransactionStatus.unknown,
  };
}

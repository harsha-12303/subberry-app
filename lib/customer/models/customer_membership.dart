import 'package:cloud_firestore/cloud_firestore.dart';

String textValue(Object? value) => value is String ? value.trim() : '';
int intValue(Object? value) =>
    value is num && value.isFinite ? value.toInt() : 0;
double decimalValue(Object? value) =>
    value is num && value.isFinite ? value.toDouble() : 0;
Map<String, dynamic> objectMap(Object? value) =>
    Map<String, dynamic>.from(value as Map);
List<String> textList(Object? value) => value is List
    ? value.whereType<String>().toList(growable: false)
    : const [];
DateTime? dateValue(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  int milliseconds => DateTime.fromMillisecondsSinceEpoch(milliseconds),
  _ => null,
};

class CustomerPlan {
  CustomerPlan.fromMap(Map<String, dynamic> data)
    : id = textValue(data['id']),
      name = textValue(data['name']),
      pricePaise = intValue(data['pricePaise']),
      validity = _validity(data['validity']),
      description = textValue(data['description']),
      benefits = textList(data['benefits']),
      usageRules = textList(data['usageRules']),
      terms = textList(data['terms']),
      startingDiscount = decimalValue(data['startingDiscount']),
      maximumDiscount = decimalValue(data['maximumDiscount']),
      minimumBillPaise = intValue(data['minimumBillPaise']),
      maximumDiscountPaise = data['maximumDiscountPaise'] == null
          ? null
          : intValue(data['maximumDiscountPaise']),
      discountIncrease = data['discountIncrease'] == null
          ? null
          : decimalValue(data['discountIncrease']),
      qualifyingPurchases = data['qualifyingPurchases'] == null
          ? null
          : intValue(data['qualifyingPurchases']),
      inactivityDays = data['inactivityDays'] == null
          ? null
          : intValue(data['inactivityDays']),
      discountDecrease = data['discountDecrease'] == null
          ? null
          : decimalValue(data['discountDecrease']);

  final String id, name, description, validity;
  final List<String> benefits, usageRules, terms;
  final int pricePaise, minimumBillPaise;
  final double startingDiscount, maximumDiscount;
  final int? maximumDiscountPaise, qualifyingPurchases, inactivityDays;
  final double? discountIncrease, discountDecrease;

  static String _validity(Object? value) {
    if (value is! Map) return '';
    final amount = intValue(value['value']);
    final unit = textValue(value['unit']);
    return unit.isEmpty || amount <= 0
        ? ''
        : '$amount ${amount == 1 && unit.endsWith('s') ? unit.substring(0, unit.length - 1) : unit}';
  }
}

class CustomerMembership {
  CustomerMembership.fromMap(this.id, Map<String, dynamic> data)
    : businessId = textValue(data['businessId']),
      businessName = textValue(data['businessName']),
      businessLogo = textValue(data['businessLogo']),
      plan = CustomerPlan.fromMap(objectMap(data['plan'])),
      start = dateValue(data['subscriptionDate']),
      expiry = dateValue(data['expiryDate']),
      status = textValue(data['status']),
      testMode = data['testMode'] == true,
      currentDiscount = decimalValue(data['currentDiscount']),
      discountLastActivityAt = dateValue(data['discountLastActivityAt']),
      savingsPaise = intValue(data['totalSavingsPaise']),
      paidAmountPaise = intValue(data['paidAmountPaise']),
      refundedAmountPaise = intValue(data['refundedAmountPaise']),
      completedVisits = intValue(data['completedVisits']);

  final String id, businessId, businessName, businessLogo, status;
  final CustomerPlan plan;
  final DateTime? start, expiry, discountLastActivityAt;
  final bool testMode;
  final double currentDiscount;
  final int savingsPaise, paidAmountPaise, refundedAmountPaise, completedVisits;

  double discountAt(DateTime now) {
    final activity = discountLastActivityAt ?? start;
    final days = plan.inactivityDays;
    final decrease = plan.discountDecrease;
    if (testMode ||
        activity == null ||
        days == null ||
        decrease == null ||
        now.difference(activity).inDays < days) {
      return currentDiscount;
    }
    final decreased = currentDiscount - decrease;
    return decreased < plan.startingDiscount
        ? plan.startingDiscount
        : decreased;
  }

  CustomerBillQuote estimateBill(int amountPaise, DateTime now) {
    final eligible = amountPaise >= plan.minimumBillPaise;
    final savings = eligible
        ? (amountPaise * discountAt(now) / 100).round()
        : 0;
    final cap = plan.maximumDiscountPaise;
    final discount = cap != null && cap < savings ? cap : savings;
    return (
      amountPaise: amountPaise,
      discountPaise: discount,
      payablePaise: amountPaise - discount,
      eligible: eligible,
    );
  }

  bool isActiveAt(DateTime now) =>
      status == 'active' && expiry?.isAfter(now) == true;
  String statusAt(DateTime now) => isActiveAt(now)
      ? 'Active'
      : status == 'active' || status == 'expired'
      ? 'Expired'
      : status == 'cancelled'
      ? 'Cancelled'
      : status == 'refunded'
      ? 'Refunded'
      : 'Inactive';
}

class CustomerBillPayment {
  CustomerBillPayment.fromMap(Map<String, dynamic> data)
    : businessName = textValue(data['businessName']),
      paidAt = dateValue(data['createdAt']),
      amountPaise = intValue(data['finalAmountPaise']),
      refundedAmountPaise = intValue(data['amountRefundedPaise']);

  final String businessName;
  final DateTime? paidAt;
  final int amountPaise, refundedAmountPaise;
}

class CustomerNotice {
  CustomerNotice.fromMap(this.id, Map<String, dynamic> data)
    : title = textValue(data['title']),
      body = textValue(data['body']),
      membershipId = textValue(data['membershipId']),
      type = textValue(data['type']),
      visibleAt = dateValue(data['visibleAt']),
      read = data['read'] == true;

  final String id, title, body, membershipId, type;
  final DateTime? visibleAt;
  final bool read;
}

typedef MembershipActivation = ({String membershipId, bool alreadyActive});

enum MembershipCheckoutStatus { ready, pending, failed, cancelled, succeeded }

class MembershipCheckout {
  MembershipCheckout.fromMap(Map<String, dynamic> data)
    : id = textValue(data['checkoutId']),
      orderId = textValue(data['orderId']),
      membershipId = textValue(data['membershipId']),
      keyId = textValue(data['keyId']),
      upiIntentUrl = textValue(data['upiIntentUrl']),
      businessName = textValue(data['businessName']),
      amountPaise = intValue(data['amountPaise']),
      refundedAmountPaise = intValue(data['refundedAmountPaise']),
      testMode = data['testMode'] != false,
      supportsDirectUpi = data['supportsDirectUpi'] == true,
      bill = data['bill'] is Map
          ? billQuoteFromMap(objectMap(data['bill']))
          : null,
      plan = CustomerPlan.fromMap(objectMap(data['plan'])),
      status = MembershipCheckoutStatus.values.byName(data['status'] as String);

  final String id, orderId, membershipId, keyId, businessName, upiIntentUrl;
  final int amountPaise, refundedAmountPaise;
  final bool testMode, supportsDirectUpi;
  final CustomerBillQuote? bill;
  final CustomerPlan plan;
  final MembershipCheckoutStatus status;
}

typedef MembershipPaymentCallback = ({
  String orderId,
  String paymentId,
  String signature,
});

typedef MembershipUpiContact = ({String email, String contact});

typedef CustomerBillQuote = ({
  int amountPaise,
  int discountPaise,
  int payablePaise,
  bool eligible,
});

CustomerBillQuote billQuoteFromMap(Map<String, dynamic> data) => (
  amountPaise: data['amountPaise'] as int,
  discountPaise: data['discountPaise'] as int,
  payablePaise: data['payablePaise'] as int,
  eligible: data['eligible'] == true,
);

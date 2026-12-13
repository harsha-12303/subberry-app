import 'dart:async';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:url_launcher/url_launcher.dart';

import '../customer_view_model.dart';
import '../models/customer_membership.dart';
import 'customer_components.dart';

class CustomerSubscriptionSuccess extends StatelessWidget {
  const CustomerSubscriptionSuccess({
    super.key,
    required this.membership,
    required this.onTab,
  });
  final CustomerMembership membership;
  final ValueChanged<int> onTab;

  void _openTab(BuildContext context, int index) {
    onTab(index);
    Navigator.of(context).popUntil((route) => route.isFirst);
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: const Text('Membership activated')),
    body: SafeArea(
      child: CustomerPageBody(
        children: [
          CustomerMessage(
            icon: Icons.check_rounded,
            title: 'You’re subscribed',
            detail: membership.testMode
                ? 'Test activation · No payment collected'
                : 'Payment confirmed',
          ),
          const SizedBox(height: 12),
          MembershipBanner(
            logo: membership.businessLogo,
            business: membership.businessName,
            planName: membership.plan.name,
            highlight: discountLabel(membership.currentDiscount),
            detail: 'Current discount',
          ),
          const SizedBox(height: 13),
          CustomerCard(
            child: Column(
              children: [
                CustomerLabelValue(
                  'Status',
                  membership.statusAt(DateTime.now()),
                ),
                CustomerLabelValue(
                  'Maximum discount',
                  discountLabel(membership.plan.maximumDiscount),
                ),
                CustomerLabelValue(
                  'Expires',
                  dateLabel(context, membership.expiry),
                ),
              ],
            ),
          ),
          const SizedBox(height: 19),
          FilledButton(
            onPressed: () => _openTab(context, 2),
            child: const Text('Go to My Subscriptions'),
          ),
          TextButton(
            onPressed: () => _openTab(context, 1),
            child: const Text('Continue Exploring'),
          ),
        ],
      ),
    ),
  );
}

class ActiveMembershipScreen extends StatelessWidget {
  const ActiveMembershipScreen({
    super.key,
    required this.model,
    required this.membership,
  });
  final CustomerViewModel model;
  final CustomerMembership membership;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final record =
          model.memberships
              .where((item) => item.id == membership.id)
              .firstOrNull ??
          membership;
      final plan = record.plan;
      final active = record.isActiveAt(model.now);
      return Scaffold(
        appBar: AppBar(title: const Text('My membership')),
        body: SafeArea(
          child: CustomerPageBody(
            children: [
              MembershipBanner(
                logo: record.businessLogo,
                business: record.businessName,
                planName: plan.name,
                highlight: discountLabel(record.discountAt(model.now)),
                detail: 'Current discount',
              ),
              const SizedBox(height: 13),
              ActiveMembershipSummary(record: record, now: model.now),
              const SizedBox(height: 13),
              PlanRules(plan: plan),
            ],
          ),
        ),
        bottomNavigationBar: active
            ? MembershipAction(
                label: 'Pay Bill',
                onPressed: () => Navigator.push(
                  context,
                  customerRoute(
                    context,
                    CustomerPayBillScreen(model: model, membership: record),
                  ),
                ),
              )
            : null,
      );
    },
  );
}

class ActiveMembershipSummary extends StatelessWidget {
  const ActiveMembershipSummary({
    super.key,
    required this.record,
    required this.now,
  });

  final CustomerMembership record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final plan = record.plan;
    final active = record.isActiveAt(now);
    final range = plan.maximumDiscount - plan.startingDiscount;
    return CustomerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Wrap(
            spacing: 8,
            runSpacing: 6,
            children: [
              CustomerPill(
                record.statusAt(now),
                muted: !active,
                icon: active
                    ? Icons.check_circle_outline
                    : Icons.schedule_outlined,
              ),
              if (record.testMode) const CustomerPill('Test membership'),
            ],
          ),
          const SizedBox(height: 11),
          const Divider(height: 1, color: customerLine),
          const SizedBox(height: 5),
          if (plan.description.isNotEmpty) ...[
            Text(plan.description, style: const TextStyle(height: 1.45)),
            const SizedBox(height: 8),
          ],
          CustomerLabelValue('Membership ID', record.id),
          CustomerLabelValue('Started', dateLabel(context, record.start)),
          CustomerLabelValue('Expires', dateLabel(context, record.expiry)),
          if (plan.validity.isNotEmpty)
            CustomerLabelValue('Validity', plan.validity),
          CustomerLabelValue(
            'Maximum discount',
            discountLabel(plan.maximumDiscount),
          ),
          if (plan.minimumBillPaise > 0)
            CustomerLabelValue(
              'Minimum eligible bill',
              moneyLabel(plan.minimumBillPaise),
            ),
          if (plan.maximumDiscountPaise case final cap?)
            CustomerLabelValue('Maximum discount per bill', moneyLabel(cap)),
          CustomerLabelValue('Completed visits', '${record.completedVisits}'),
          CustomerLabelValue('Total savings', moneyLabel(record.savingsPaise)),
          if (range > 0 && plan.discountIncrease != null) ...[
            const SizedBox(height: 9),
            const Text('Discount progress'),
            const SizedBox(height: 6),
            LinearProgressIndicator(
              value: ((record.discountAt(now) - plan.startingDiscount) / range)
                  .clamp(0, 1)
                  .toDouble(),
              semanticsLabel: 'Discount progress',
              minHeight: 5,
              borderRadius: const BorderRadius.all(Radius.circular(5)),
            ),
          ],
        ],
      ),
    );
  }
}

class CustomerPayBillScreen extends StatefulWidget {
  const CustomerPayBillScreen({
    super.key,
    required this.model,
    required this.membership,
  });
  final CustomerViewModel model;
  final CustomerMembership membership;

  @override
  State<CustomerPayBillScreen> createState() => _CustomerPayBillScreenState();
}

class _CustomerPayBillScreenState extends State<CustomerPayBillScreen> {
  final _amount = TextEditingController();
  Timer? _quoteTimer;
  int _quoteRevision = 0;
  CustomerBillQuote? _quote;
  CustomerBillQuote? _estimate;
  String? _error;
  bool _busy = false;
  bool _quoting = false;
  bool _quoteFailed = false;
  bool get _preview => widget.membership.testMode;
  bool get _mockEnabled =>
      !kReleaseMode &&
      const bool.fromEnvironment('USE_FIREBASE_EMULATORS') &&
      widget.model.testMode &&
      _preview;

  Future<void> _payBill() async {
    final quote = _quote;
    if (_busy || quote == null || quote.payablePaise < 100) return;
    if (_mockEnabled) {
      await showDialog<void>(
        context: context,
        builder: (context) => AlertDialog(
          title: const Text('Mock UPI payment'),
          content: const Text(
            'Simulated payment only. No payment was made or verified.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context),
              child: const Text('Close'),
            ),
          ],
        ),
      );
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final uri = await widget.model.repository.prepareDirectBillPayment(
        widget.membership.id,
        quote,
      );
      if (!mounted || ModalRoute.isCurrentOf(context) != true) return;
      FocusManager.instance.primaryFocus?.unfocus();
      await showModalBottomSheet<void>(
        context: context,
        isScrollControlled: true,
        useSafeArea: true,
        builder: (_) => _BillUpiPaymentSheet(
          uri: uri,
          businessName: widget.membership.businessName,
          payablePaise: quote.payablePaise,
        ),
      );
    } catch (error) {
      if (!mounted) return;
      _amountChanged(_amount.text);
      setState(() => _error = customerPaymentError(error));
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  void dispose() {
    _quoteTimer?.cancel();
    _amount.dispose();
    super.dispose();
  }

  void _amountChanged(String value) {
    _quoteTimer?.cancel();
    final revision = ++_quoteRevision;
    final amount = parseCustomerBill(value);
    setState(() {
      _quote = null;
      _estimate = amount == null
          ? null
          : widget.membership.estimateBill(amount, widget.model.now);
      _quoteFailed = false;
      _quoting = amount != null;
      _error = amount == null && value.trim().isNotEmpty
          ? 'Enter a valid bill amount.'
          : null;
    });
    if (amount != null) {
      _quoteTimer = Timer(const Duration(milliseconds: 350), () {
        unawaited(_calculate(amount, revision));
      });
    }
  }

  Future<void> _calculate(int amount, int revision) async {
    try {
      final quote = await widget.model.quoteBill(widget.membership.id, amount);
      if (mounted && revision == _quoteRevision) setState(() => _quote = quote);
    } catch (error) {
      if (mounted && revision == _quoteRevision) {
        setState(() {
          _error = customerPaymentError(error);
          _quoteFailed = true;
        });
      }
    } finally {
      if (mounted && revision == _quoteRevision) {
        setState(() => _quoting = false);
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    final record = widget.membership;
    final quote = _quote ?? _estimate;
    final canQuote = _preview
        ? widget.model.testMode
        : record.isActiveAt(widget.model.now);
    return Scaffold(
      appBar: AppBar(title: const Text('Pay Bill')),
      body: SafeArea(
        child: CustomerPageBody(
          children: [
            MembershipBanner(
              logo: record.businessLogo,
              business: record.businessName,
              planName: record.plan.name,
              highlight: discountLabel(record.discountAt(widget.model.now)),
              detail: 'Current discount',
            ),
            const SizedBox(height: 10),
            if (_preview) ...[
              const CustomerMessage(
                icon: Icons.payments_outlined,
                title: 'Test estimate',
                detail: 'Preview your discount without making a payment.',
              ),
              const SizedBox(height: 10),
            ],
            CustomerCard(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  const CustomerHeader('Bill estimate', section: true),
                  const SizedBox(height: 10),
                  TextField(
                    controller: _amount,
                    enabled: canQuote && !_busy,
                    keyboardType: const TextInputType.numberWithOptions(
                      decimal: true,
                    ),
                    decoration: InputDecoration(
                      labelText: _preview ? 'Test bill amount' : 'Bill amount',
                      prefixText: '₹ ',
                      errorText: _error,
                      errorMaxLines: 3,
                    ),
                    onChanged: _amountChanged,
                  ),
                  const SizedBox(height: 8),
                  if (_quoting)
                    const Text('Confirming discount…')
                  else if (_quoteFailed)
                    TextButton(
                      onPressed: canQuote && !_busy
                          ? () => _amountChanged(_amount.text)
                          : null,
                      child: const Text('Retry estimate'),
                    ),
                  CustomerLabelValue(
                    'Bill amount',
                    quote == null ? '—' : moneyLabel(quote.amountPaise),
                  ),
                  CustomerLabelValue(
                    'Membership discount',
                    quote == null ? '—' : moneyLabel(quote.discountPaise),
                  ),
                  if (quote?.eligible == false)
                    Text(
                      'This bill is below the minimum of ${moneyLabel(record.plan.minimumBillPaise)}.',
                      style: const TextStyle(color: customerMuted),
                    ),
                  if (!_preview && quote != null && quote.payablePaise < 100)
                    const Text('The amount payable must be at least ₹1.'),
                  const SizedBox(height: 7),
                  DecoratedBox(
                    decoration: BoxDecoration(
                      color: customerTint,
                      borderRadius: BorderRadius.circular(9),
                    ),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 5,
                      ),
                      child: CustomerLabelValue(
                        _quote == null && _estimate != null
                            ? 'Estimated total'
                            : 'Total payable',
                        quote == null ? '—' : moneyLabel(quote.payablePaise),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
      bottomNavigationBar: _preview && !_mockEnabled
          ? null
          : MembershipAction(
              label: _mockEnabled ? 'Simulate UPI payment' : 'Pay with UPI',
              onPressed:
                  canQuote && !_busy && (_quote?.payablePaise ?? 0) >= 100
                  ? _payBill
                  : null,
            ),
    );
  }
}

class _BillUpiPaymentSheet extends StatefulWidget {
  const _BillUpiPaymentSheet({
    required this.uri,
    required this.businessName,
    required this.payablePaise,
  });

  final Uri uri;
  final String businessName;
  final int payablePaise;

  @override
  State<_BillUpiPaymentSheet> createState() => _BillUpiPaymentSheetState();
}

class _BillUpiPaymentSheetState extends State<_BillUpiPaymentSheet> {
  static const _upi = MethodChannel('subberry/upi');
  bool _opening = false;
  bool _opened = false;
  String? _status;

  Future<void> _openUpiApp() async {
    setState(() => _opening = true);
    var opened = false;
    String? responseCode;
    var failed = false;
    try {
      if (!kIsWeb && defaultTargetPlatform == TargetPlatform.android) {
        final result = await _upi.invokeMapMethod<String, Object?>('openBill', {
          'url': widget.uri.toString(),
        });
        opened = result?['opened'] == true;
        failed = result?['failed'] == true;
        responseCode = result?['responseCode'] as String?;
      } else {
        opened = await launchUrl(
          widget.uri,
          mode: LaunchMode.externalApplication,
        );
      }
    } on PlatformException {
      // The UPI app could not be opened.
    }
    if (!mounted) return;
    setState(() {
      _opening = false;
      _opened = opened;
      _status = switch ((opened, failed, responseCode)) {
        (false, _, _) => 'Could not open a UPI app.',
        (true, true, final code?) =>
          'The UPI app declined the payment. Code: $code.',
        (true, true, null) =>
          'The UPI app declined the payment without a code.',
        (true, false, final code?) =>
          'UPI response code: $code. Check the payment status in your UPI app.',
        _ => 'Check the payment status in your UPI app before trying again.',
      };
    });
  }

  @override
  Widget build(BuildContext context) {
    final upiId = widget.uri.queryParameters['pa']!;
    return SafeArea(
      top: false,
      child: SingleChildScrollView(
        padding: const EdgeInsets.fromLTRB(20, 18, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const CustomerHeader('UPI payment', section: true),
            const SizedBox(height: 4),
            Text(widget.businessName),
            const SizedBox(height: 12),
            CustomerLabelValue('Business UPI ID', upiId),
            CustomerLabelValue(
              'Amount to pay',
              moneyLabel(widget.payablePaise),
            ),
            if (_status case final status?) ...[
              const SizedBox(height: 10),
              Text(status),
            ],
            const SizedBox(height: 14),
            FilledButton(
              onPressed: _opening || _opened ? null : _openUpiApp,
              child: const Text('Open UPI app'),
            ),
          ],
        ),
      ),
    );
  }
}

class MembershipAction extends StatelessWidget {
  const MembershipAction({super.key, required this.label, this.onPressed});
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: customerLine)),
    ),
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: customerContentWidth),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(18, 9, 18, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(onPressed: onPressed, child: Text(label)),
            ),
          ),
        ),
      ),
    ),
  );
}

class MembershipBanner extends StatelessWidget {
  const MembershipBanner({
    super.key,
    required this.logo,
    required this.business,
    required this.planName,
    required this.highlight,
    required this.detail,
    this.icon = Icons.storefront_outlined,
  });
  final String logo, business, planName, highlight, detail;
  final IconData icon;

  @override
  Widget build(BuildContext context) => CustomerDiscountPanel(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            CustomerAvatar(url: logo, size: 43, icon: icon),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    business,
                    style: const TextStyle(color: customerTint, fontSize: 12),
                  ),
                  const SizedBox(height: 2),
                  Text(
                    planName,
                    style: const TextStyle(
                      color: Colors.white,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                ],
              ),
            ),
            const Icon(
              Icons.card_membership_outlined,
              color: customerTint,
              size: 20,
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Divider(color: Color(0xFF7280A8), height: 1),
        const SizedBox(height: 8),
        Wrap(
          spacing: 9,
          runSpacing: 3,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            Text(
              highlight,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 25,
                fontWeight: FontWeight.w800,
              ),
            ),
            Text(
              detail,
              style: const TextStyle(color: customerTint, fontSize: 12),
            ),
          ],
        ),
      ],
    ),
  );
}

class PlanRules extends StatelessWidget {
  const PlanRules({super.key, required this.plan});
  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) {
    final increase = plan.discountIncrease;
    final needed = plan.qualifyingPurchases;
    final inactivity = plan.inactivityDays;
    final decrease = plan.discountDecrease;
    final rules = [
      ...plan.usageRules,
      if (increase != null && needed != null)
        'Discount increases by ${discountLabel(increase)} after every $needed qualifying ${needed == 1 ? 'purchase' : 'purchases'}.',
      if (inactivity != null && decrease != null)
        'Discount decreases by ${discountLabel(decrease)} after $inactivity inactive days.',
    ];
    return CustomerCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          if (plan.benefits.isNotEmpty) ...[
            _ruleSection(context, 'Membership benefits', plan.benefits),
            const SizedBox(height: 10),
          ],
          if (rules.isNotEmpty) ...[
            _ruleSection(context, 'Usage and discount rules', rules),
            const SizedBox(height: 10),
          ],
          _ruleSection(
            context,
            'Terms and conditions',
            plan.terms.isEmpty
                ? const ['The business has not provided plan terms.']
                : plan.terms,
          ),
        ],
      ),
    );
  }

  Widget _ruleSection(
    BuildContext context,
    String heading,
    List<String> values,
  ) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        heading,
        style: Theme.of(context).textTheme.titleSmall
            ?.copyWith(fontWeight: FontWeight.w700),
      ),
      for (final value in values)
        Padding(
          padding: const EdgeInsets.only(top: 6),
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Padding(
                padding: EdgeInsets.only(top: 5),
                child: Icon(Icons.circle, size: 5, color: customerAction),
              ),
              const SizedBox(width: 8),
              Expanded(
                child: Text(
                  value,
                  style: const TextStyle(color: customerMuted, height: 1.4),
                ),
              ),
            ],
          ),
        ),
    ],
  );
}

import 'dart:async';
import 'dart:math';

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../membership_reward_presentation.dart';
import '../customer_view_model.dart';
import '../models/customer_membership.dart';
import '../models/customer_passport_progress.dart';
import 'customer_components.dart';
import 'customer_membership_checkout_screen.dart';
import 'customer_passport_sections.dart';
import 'customer_tier_style.dart';
import 'customer_wallet_card.dart';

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
            detail: membership.plan.pricePaise == 0
                ? 'Free membership activated'
                : membership.testMode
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
            onPressed: () => _openTab(context, 1),
            child: const Text('Go to My Subscriptions'),
          ),
          TextButton(
            onPressed: () => _openTab(context, 0),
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
      final now = model.now;
      final saved = model.memberships
          .where(
            (item) =>
                item.id == membership.id &&
                item.businessId == membership.businessId,
          )
          .firstOrNull;
      final record = saved ?? membership;
      final error = model.membershipError != null;
      final missing = saved == null && model.membershipsConfirmed;
      final loading = saved == null && model.loadingMemberships && !error;
      final unavailable = error || missing || loading;
      final plan = record.plan;
      final rewards = plan.rewards;
      final hasLegacyStreak =
          rewards == null &&
          record.tierIndex != null &&
          record.displayedLoyaltyProgress != null &&
          plan.tierVisits != null;
      final progression = rewards == null
          ? null
          : CustomerPassportProgress(record, now, rewards);
      final active = record.isActiveAt(now);

      return Scaffold(
        backgroundColor: customerSurface,
        appBar: AppBar(
          toolbarHeight: 56,
          leadingWidth: 53,
          titleSpacing: 0,
          backgroundColor: customerSurface,
          foregroundColor: customerInk,
          surfaceTintColor: Colors.transparent,
          leading: Navigator.canPop(context)
              ? Center(
                  child: IconButton(
                    tooltip: MaterialLocalizations.of(context)
                        .backButtonTooltip,
                    onPressed: () => Navigator.maybePop(context),
                    icon: const Icon(Icons.arrow_back_rounded, size: 19),
                    style: IconButton.styleFrom(backgroundColor: Colors.white),
                  ),
                )
              : null,
          title: const Text(
            'Membership',
            style: TextStyle(fontSize: 18, fontWeight: FontWeight.w800),
          ),
        ),
        body: SafeArea(
          bottom: unavailable,
          child: CustomerPageBody(
            padding: const EdgeInsets.fromLTRB(14, 8, 14, 18),
            children: [
              if (loading)
                const LinearProgressIndicator(
                  semanticsLabel: 'Loading membership',
                )
              else if (error)
                CustomerMessage(
                  icon: Icons.cloud_off_outlined,
                  title: 'Could not load membership',
                  actionLabel: 'Try again',
                  onAction: model.watchMemberships,
                )
              else if (missing)
                const CustomerMessage(
                  icon: Icons.card_membership_outlined,
                  title: 'Membership unavailable',
                  detail: 'This membership is no longer in your wallet.',
                )
              else ...[
                PassportDiscountSummary(membership: record, now: now),
                const SizedBox(height: 12),
                PassportSpendRewards(progress: progression),
                const SizedBox(height: 12),
                if (hasLegacyStreak)
                  _LoyaltyPassport(record: record, now: now)
                else
                  PassportLoyaltyStreak(progress: progression),
                const SizedBox(height: 12),
                PassportNextOpportunity(
                  progress: progression,
                  planMaximumDiscount: plan.maximumDiscount,
                ),
                const SizedBox(height: 12),
                _PassportActivity(
                  key: ValueKey((model.uid, record.businessId, record.id)),
                  model: model,
                  membership: record,
                ),
                const SizedBox(height: 6),
                _PassportExpansion(
                  title: 'Membership Benefits & Rules',
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      CustomerLabelValue('Membership ID', record.id),
                      CustomerLabelValue('Plan', plan.name),
                      CustomerLabelValue(
                        'Total visits',
                        '${record.completedVisits}',
                      ),
                      CustomerLabelValue(
                        'Total saved',
                        passportMoneyLabel(context, record.savingsPaise),
                      ),
                      if (record.start != null)
                        CustomerLabelValue(
                          'Started',
                          dateLabel(context, record.start),
                        ),
                      if (plan.validity.isNotEmpty)
                        CustomerLabelValue('Plan validity', plan.validity),
                      CustomerLabelValue(
                        'Maximum discount',
                        discountLabel(plan.maximumDiscount),
                      ),
                      if (plan.minimumBillPaise > 0)
                        CustomerLabelValue(
                          'Minimum bill for a discount',
                          moneyLabel(plan.minimumBillPaise),
                        ),
                      if (plan.maximumDiscountPaise case final cap?)
                        CustomerLabelValue(
                          'Maximum savings per bill',
                          moneyLabel(cap),
                        ),
                      if (plan.description.isNotEmpty) Text(plan.description),
                      const SizedBox(height: 8),
                      if (progression != null)
                        Text(
                          'Discount tiers · ${[for (var i = 0; i < passportTierNames.length; i++) '${passportTierNames[i]} ${discountLabel(passportTierThresholds[i])}'].join(' · ')}',
                        ),
                      PlanRules(plan: plan),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: unavailable
            ? null
            : MembershipAction(
                passport: true,
                label: active
                    ? 'Pay Bill'
                    : 'Pay Bill · ${record.statusAt(now)}',
                onPressed: active
                    ? () => Navigator.push(
                        context,
                        customerRoute(
                          context,
                          CustomerPayBillScreen(
                            model: model,
                            membership: record,
                          ),
                        ),
                      )
                    : null,
              ),
      );
    },
  );
}

class _PassportExpansion extends StatefulWidget {
  const _PassportExpansion({required this.title, required this.child});
  final String title;
  final Widget child;

  @override
  State<_PassportExpansion> createState() => _PassportExpansionState();
}

class _PassportExpansionState extends State<_PassportExpansion> {
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Material(
    color: Colors.white,
    borderRadius: BorderRadius.circular(customerControlRadius),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      tilePadding: const EdgeInsets.symmetric(horizontal: 16),
      minTileHeight: 44,
      dense: true,
      iconColor: customerInk,
      collapsedIconColor: customerMuted,
      onExpansionChanged: (value) => setState(() => _expanded = value),
      trailing: AnimatedRotation(
        turns: _expanded ? .25 : 0,
        duration: MediaQuery.disableAnimationsOf(context)
            ? Duration.zero
            : passportMotion,
        child: DecoratedBox(
          decoration: const BoxDecoration(
            color: customerTint,
            shape: BoxShape.circle,
          ),
          child: const Padding(
            padding: EdgeInsets.all(4),
            child: Icon(Icons.chevron_right_rounded, size: 17),
          ),
        ),
      ),
      title: Text(
        widget.title,
        style: const TextStyle(
          color: customerInk,
          fontSize: 14,
          fontWeight: FontWeight.w700,
        ),
      ),
      shape: const Border(),
      collapsedShape: const Border(),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 10),
      expandedCrossAxisAlignment: CrossAxisAlignment.stretch,
      children: [widget.child],
    ),
  );
}

class _LoyaltyPassport extends StatelessWidget {
  const _LoyaltyPassport({required this.record, required this.now});
  final CustomerMembership record;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final plan = record.plan;
    final tier = record.tierIndexAt(now)!;
    final progress = record.loyaltyProgressAt(now)!;
    final thresholds = record.loyaltyThresholds!;
    const names = ['Bronze', 'Silver', 'Gold', 'Platinum'];
    const icons = [
      Icons.military_tech,
      Icons.workspace_premium,
      Icons.emoji_events,
      Icons.diamond,
    ];
    final next = tier < 3 ? tier + 1 : null;
    final required = next == null ? 0 : thresholds[next] - thresholds[tier];
    final achieved = next == null
        ? 0
        : (progress - thresholds[tier]).clamp(0, required);
    final stampCount = required.clamp(0, 12);
    final activity = record.discountLastActivityAt ?? record.start;
    final due = activity != null && plan.inactivityDays != null
        ? activity.add(Duration(days: plan.inactivityDays!))
        : null;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (next != null) ...[
          CustomerCard(
            gradient: customerTierStyles[next].gradient,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const CustomerPill(
                  'Next milestone',
                  icon: Icons.rocket_launch_outlined,
                ),
                const SizedBox(height: 10),
                Text(
                  'Unlock ${names[next]}',
                  style: Theme.of(context).textTheme.titleLarge
                      ?.copyWith(fontWeight: FontWeight.w800),
                ),
                const SizedBox(height: 4),
                Text(
                  'Your next discount: ${discountLabel((plan.startingDiscount + (plan.maximumDiscount - plan.startingDiscount) * next / 3).roundToDouble())}',
                ),
                const SizedBox(height: 12),
                if (stampCount > 0)
                  PassportCheckpointTrack(
                    label: 'Qualifying visits',
                    position: achieved / required,
                    completed: achieved,
                    count: stampCount,
                    hasUpcoming: record.isActiveAt(now),
                  ),
                const SizedBox(height: 8),
                Text(
                  '${(required - achieved).clamp(0, required)} qualifying visits to upgrade',
                  style: const TextStyle(fontWeight: FontWeight.w700),
                ),
                if (required > stampCount)
                  Text(
                    '$achieved of $required visits',
                    style: const TextStyle(color: customerMuted, fontSize: 12),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 13),
        ],
        CustomerCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  const Icon(loyaltyStreakIcon, size: 16),
                  const SizedBox(width: 6),
                  Expanded(
                    child: Text(
                      '$loyaltyStreakLabel journey',
                      style: Theme.of(context).textTheme.titleMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              LayoutBuilder(
                builder: (context, constraints) {
                  final columns =
                      constraints.maxWidth >=
                          MediaQuery.textScalerOf(context).scale(280)
                      ? 4
                      : 2;
                  final width =
                      (constraints.maxWidth - (columns - 1) * 7) / columns;
                  return Wrap(
                    spacing: 7,
                    runSpacing: 7,
                    children: [
                      for (var i = 0; i < names.length; i++)
                        Container(
                          width: width,
                          padding: const EdgeInsets.symmetric(
                            vertical: 10,
                            horizontal: 3,
                          ),
                          decoration: BoxDecoration(
                            color: i <= tier ? customerTint : customerLine,
                            borderRadius: BorderRadius.circular(12),
                          ),
                          child: Column(
                            children: [
                              Icon(
                                i <= tier ? icons[i] : Icons.lock_outline,
                                color: customerInk,
                                size: 22,
                              ),
                              const SizedBox(height: 5),
                              Text(
                                names[i],
                                textAlign: TextAlign.center,
                                style: const TextStyle(
                                  fontWeight: FontWeight.w700,
                                  fontSize: 11,
                                ),
                              ),
                              Text(
                                discountLabel(
                                  (plan.startingDiscount +
                                          (plan.maximumDiscount -
                                                  plan.startingDiscount) *
                                              i /
                                              3)
                                      .roundToDouble(),
                                ),
                                style: const TextStyle(
                                  fontWeight: FontWeight.w800,
                                ),
                              ),
                            ],
                          ),
                        ),
                    ],
                  );
                },
              ),
              if (due != null && tier > 0) ...[
                const SizedBox(height: 12),
                Text(
                  due.isAfter(now)
                      ? '${(due.difference(now).inHours / 24).ceil()} days until ${dateLabel(context, due)}. One tier may be lost after each inactive period.'
                      : 'Inactivity period ended ${dateLabel(context, due)}. Tier status updates after verification.',
                  style: const TextStyle(color: customerMuted, fontSize: 12),
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class _PassportActivity extends StatefulWidget {
  const _PassportActivity({
    super.key,
    required this.model,
    required this.membership,
  });
  final CustomerViewModel model;
  final CustomerMembership membership;

  @override
  State<_PassportActivity> createState() => _PassportActivityState();
}

class _PassportActivityState extends State<_PassportActivity> {
  late Stream<List<CustomerBillPayment>> _transactions = _watch();

  Stream<List<CustomerBillPayment>> _watch() =>
      widget.model.repository.watchBillPayments(widget.model.uid);

  @override
  Widget build(BuildContext context) =>
      StreamBuilder<List<CustomerBillPayment>>(
        stream: _transactions,
        builder: (context, snapshot) {
          final membership = widget.membership;
          final records =
              snapshot.data
                  ?.where(
                    (item) =>
                        item.verified &&
                        membership.businessId.isNotEmpty &&
                        item.membershipId == membership.id &&
                        item.businessId == membership.businessId,
                  )
                  .toList()
                ?..sort(
                  (a, b) => (b.paidAt?.millisecondsSinceEpoch ?? 0).compareTo(
                    a.paidAt?.millisecondsSinceEpoch ?? 0,
                  ),
                );
          return _PassportExpansion(
            title: 'Bill & Reward History',
            child: _history(
              snapshot,
              records?.where(
                (item) =>
                    item.savingsPaise > 0 ||
                    (item.rewardProgress?.spendPaise ?? 0) > 0 ||
                    item.rewardProgress?.visit == 'counted' ||
                    (item.rewardProgress == null &&
                        membership.plan.rewards != null &&
                        item.amountPaise > item.refundedAmountPaise),
              ),
            ),
          );
        },
      );

  Widget _history(
    AsyncSnapshot<List<CustomerBillPayment>> snapshot,
    Iterable<CustomerBillPayment>? records,
  ) {
    if (snapshot.hasError) {
      return TextButton(
        onPressed: () => setState(() => _transactions = _watch()),
        child: const Text('Could not load bill activity. Retry'),
      );
    }
    if (records == null) return const LinearProgressIndicator();
    if (records.isEmpty) {
      final membership = widget.membership;
      if (membership.totalSpendingPaise > 0 || membership.completedVisits > 0) {
        return Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            const Text(
              'Individual bill details are unavailable for this progress.',
              style: TextStyle(color: customerMuted),
            ),
            if (membership.totalSpendingPaise > 0)
              CustomerLabelValue(
                'Spend credited',
                moneyLabel(membership.totalSpendingPaise),
              ),
            if (membership.completedVisits > 0)
              CustomerLabelValue(
                'Visits credited',
                '${membership.completedVisits}',
              ),
          ],
        );
      }
      return const Text(
        'No reward activity yet.',
        style: TextStyle(color: customerMuted),
      );
    }
    return Column(
      children: [
        for (final item in records)
          CustomerLabelValue(
            dateLabel(context, item.paidAt),
            [
              if (item.savingsPaise > 0)
                'Saved ${moneyLabel(item.savingsPaise)}',
              if ((item.rewardProgress?.spendPaise ?? 0) > 0)
                '${moneyLabel(item.rewardProgress!.spendPaise!)} toward Spend Rewards',
              if (item.rewardProgress?.visit == 'counted')
                'Streak credit earned',
              if (item.rewardProgress == null && item.savingsPaise == 0)
                'Verified bill · ${moneyLabel(item.amountPaise - item.refundedAmountPaise)} paid',
            ].join('\n'),
          ),
      ],
    );
  }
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
              'Minimum bill for a discount',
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
  static const _storage = FlutterSecureStorage();
  final _amount = TextEditingController();
  Timer? _quoteTimer;
  int _quoteRevision = 0;
  CustomerBillQuote? _quote;
  CustomerBillQuote? _estimate;
  String? _error;
  bool _quoting = false;
  bool _quoteFailed = false;
  bool get _preview => widget.membership.testMode;
  bool get _mockEnabled =>
      !kReleaseMode &&
      const bool.fromEnvironment('USE_FIREBASE_EMULATORS') &&
      widget.model.testMode &&
      _preview;

  String get _attemptKey =>
      'bill_checkout_v1_${widget.model.uid}_${widget.membership.id}';

  Future<void> _simulatePayment() => showDialog<void>(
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

  Future<MembershipCheckout> _prepareBill(CustomerBillQuote quote) async {
    final repository = widget.model.repository;
    final membershipId = widget.membership.id;
    final stored = (await _storage.read(key: _attemptKey))?.split(':');
    final previousId = stored?.first;
    final previousAmount = int.tryParse(stored?.last ?? '');
    if (previousId != null &&
        previousAmount != null &&
        previousAmount != quote.amountPaise) {
      try {
        await repository.abandonBillCheckout(membershipId, previousId);
      } catch (error) {
        if (mounted) {
          _amount.text = (previousAmount / 100).toStringAsFixed(2);
          _amountChanged(_amount.text);
          setState(() => _error = customerPaymentError(error));
        }
        rethrow;
      }
    }
    final random = Random.secure();
    final attemptId = previousId != null && previousAmount == quote.amountPaise
        ? previousId
        : List.generate(
            16,
            (_) => random.nextInt(256).toRadixString(16).padLeft(2, '0'),
          ).join();
    if (attemptId != previousId) {
      await _storage.write(
        key: _attemptKey,
        value: '$attemptId:${quote.amountPaise}',
      );
    }
    return repository.prepareBillCheckout(
      membershipId,
      quote.amountPaise,
      attemptId,
    );
  }

  Future<void> _finishBill() async {
    await _storage.delete(key: _attemptKey);
    if (mounted) Navigator.pop(context);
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

  bool get _canQuote => _preview
      ? widget.model.testMode
      : widget.membership.isActiveAt(widget.model.now);

  @override
  Widget build(BuildContext context) {
    if (!_preview) {
      return CustomerMembershipCheckoutScreen.bill(
        model: widget.model,
        membership: widget.membership,
        quote: _canQuote ? _quote : null,
        prepareBill: _prepareBill,
        billEntry: _billEntry,
        onBillDone: _finishBill,
      );
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Pay Bill')),
      body: SafeArea(
        child: CustomerPageBody(
          children: [_billEntry(context, null, false, false)],
        ),
      ),
      bottomNavigationBar: !_mockEnabled
          ? null
          : MembershipAction(
              label: 'Simulate UPI payment',
              onPressed: _canQuote && (_quote?.payablePaise ?? 0) >= 100
                  ? _simulatePayment
                  : null,
            ),
    );
  }

  Widget _billEntry(
    BuildContext context,
    CustomerBillQuote? checkoutQuote,
    bool locked,
    bool paid,
  ) {
    if (paid) return const SizedBox.shrink();
    final record = widget.membership;
    final confirmed = checkoutQuote ?? _quote;
    final quote = confirmed ?? _estimate;
    final discount = record.discountAt(widget.model.now);
    final theme = Theme.of(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            CustomerAvatar(url: record.businessLogo, size: 46),
            const SizedBox(width: 12),
            Expanded(
              child: Wrap(
                spacing: 10,
                runSpacing: 6,
                crossAxisAlignment: WrapCrossAlignment.center,
                children: [
                  Text(
                    record.businessName,
                    style: theme.textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.w700,
                      color: customerInk,
                    ),
                  ),
                  if (discount > 0)
                    DecoratedBox(
                      decoration: BoxDecoration(
                        color: customerTint,
                        borderRadius: BorderRadius.circular(20),
                      ),
                      child: Padding(
                        padding: const EdgeInsets.symmetric(
                          horizontal: 10,
                          vertical: 4,
                        ),
                        child: Text(
                          '${discountLabel(discount)} off',
                          style: theme.textTheme.labelMedium?.copyWith(
                            fontWeight: FontWeight.w700,
                            color: customerInk,
                          ),
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 18),
        if (_preview) ...[
          const CustomerMessage(
            icon: Icons.payments_outlined,
            title: 'Test estimate',
            detail: 'Preview your discount without making a payment.',
          ),
          const SizedBox(height: 12),
        ],
        CustomerCard(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              TextField(
                controller: _amount,
                enabled: _canQuote && !locked,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                style: theme.textTheme.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w700,
                  color: customerInk,
                ),
                decoration: InputDecoration(
                  labelText: _preview ? 'Test bill amount' : 'Bill amount',
                  floatingLabelBehavior: FloatingLabelBehavior.always,
                  prefixIcon: const Center(widthFactor: 1, child: Text('₹')),
                  prefixIconConstraints: const BoxConstraints(minWidth: 44),
                  errorText: _error,
                  errorMaxLines: 3,
                ),
                onChanged: _amountChanged,
              ),
              if (_quoting) ...[
                const SizedBox(height: 10),
                const Text(
                  'Confirming total…',
                  style: TextStyle(color: customerMuted),
                ),
              ] else if (_quoteFailed)
                Align(
                  alignment: AlignmentDirectional.centerStart,
                  child: TextButton(
                    onPressed: _canQuote && !locked
                        ? () => _amountChanged(_amount.text)
                        : null,
                    child: const Text('Retry estimate'),
                  ),
                ),
              if (quote != null) ...[
                const SizedBox(height: 14),
                if (quote.discountPaise > 0)
                  CustomerLabelValue(
                    'Membership discount',
                    '−${moneyLabel(quote.discountPaise)}',
                  ),
                if (!quote.eligible)
                  Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(
                      'Discount applies to bills of ${moneyLabel(record.plan.minimumBillPaise)} or more.',
                      style: const TextStyle(color: customerMuted),
                    ),
                  ),
                if (!_preview && quote.payablePaise < 100)
                  const Text('The amount payable must be at least ₹1.'),
                const Divider(height: 16, color: customerLine),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.center,
                  children: [
                    Expanded(
                      child: Text(
                        confirmed == null ? 'Estimated total' : 'Total payable',
                        style: theme.textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.w700,
                          color: customerInk,
                        ),
                      ),
                    ),
                    Text(
                      moneyLabel(quote.payablePaise),
                      style: theme.textTheme.titleLarge?.copyWith(
                        fontWeight: FontWeight.w800,
                        color: customerInk,
                      ),
                    ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    );
  }
}

class MembershipAction extends StatelessWidget {
  const MembershipAction({
    super.key,
    required this.label,
    this.onPressed,
    this.icon,
    this.passport = false,
  });
  final String label;
  final VoidCallback? onPressed;
  final IconData? icon;
  final bool passport;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: passport ? customerSurface : Colors.white,
      border: passport
          ? null
          : const Border(top: BorderSide(color: customerLine)),
    ),
    child: SafeArea(
      top: false,
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: customerContentWidth),
          child: Padding(
            padding: passport
                ? const EdgeInsets.fromLTRB(20, 6, 20, 8)
                : const EdgeInsets.fromLTRB(18, 9, 18, 10),
            child: SizedBox(
              width: double.infinity,
              child: FilledButton(
                onPressed: onPressed,
                style: passport
                    ? FilledButton.styleFrom(
                        minimumSize: const Size(0, 46),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        backgroundColor: customerAction,
                        foregroundColor: Colors.white,
                        shape: RoundedRectangleBorder(
                          borderRadius: BorderRadius.circular(
                            customerControlRadius,
                          ),
                        ),
                      )
                    : null,
                child: icon == null
                    ? Text(label)
                    : Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Icon(icon, size: passport ? 14 : 18),
                          const SizedBox(width: 8),
                          Flexible(
                            child: Text(label, textAlign: TextAlign.center),
                          ),
                          if (passport) ...[
                            const SizedBox(width: 8),
                            const Icon(Icons.arrow_forward_rounded, size: 14),
                          ],
                        ],
                      ),
              ),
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

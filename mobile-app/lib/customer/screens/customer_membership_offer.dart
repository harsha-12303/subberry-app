import 'package:flutter/material.dart';

import '../../core/membership_rewards.dart';
import '../models/customer_membership.dart';
import '../models/customer_passport_progress.dart';
import 'customer_components.dart';

class CustomerMembershipOffer extends StatelessWidget {
  const CustomerMembershipOffer({super.key, required this.plan});

  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) {
    final rewards = plan.rewards;
    final visits = plan.tierVisits;
    final rules = [
      if (rewards != null) ...[
        (
          'Missed months',
          'Each calendar month without an eligible visit reduces your streak by one level. Your streak cannot drop below Level 0.',
        ),
        (
          'Additional visits',
          'Only the first eligible visit each calendar month adds a streak level. Payments on additional visits still count toward Spending Rewards.',
        ),
        (
          'Eligible visits',
          'A bill must meet the minimum purchase to count toward the Loyalty Streak. Spending checkpoints are based on verified amounts paid after refunds.',
        ),
      ] else if (plan.inactivityDays case final days?)
        (
          'Inactivity',
          visits != null
              ? 'After each $days-day inactive period, you move down one tier, never below Bronze.'
              : 'Discounts may decrease after $days days of inactivity.',
        ),
      if (plan.maximumDiscountPaise case final cap?)
        (
          'Discount per bill',
          'Savings are capped at ${membershipAmountLabel(cap)} per bill.',
        ),
      if (plan.usageRules.isNotEmpty)
        ('Usage rules', plan.usageRules.join('\n\n')),
      if (plan.terms.isNotEmpty)
        ('Terms and conditions', plan.terms.join('\n\n')),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 16,
      children: [
        _OfferCard(plan: plan),
        if (rewards != null || visits != null) _OfferTierJourney(plan: plan),
        if (rewards != null)
          _OfferRewards(
            rewards: rewards,
            maximumDiscount: plan.maximumDiscount,
          ),
        if (plan.benefits.isNotEmpty || plan.description.isNotEmpty)
          Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 5,
            children: [
              const CustomerHeader('Membership benefits', section: true),
              if (plan.description.isNotEmpty) Text(plan.description),
              for (final benefit in plan.benefits) Text('• $benefit'),
            ],
          ),
        if (rules.isNotEmpty)
          CustomerCard(
            padding: EdgeInsets.zero,
            child: ExpansionTile(
              title: const Text(
                'Membership rules',
                style: TextStyle(fontWeight: FontWeight.w700),
              ),
              leading: const Icon(Icons.info_outline_rounded, size: 19),
              tilePadding: const EdgeInsets.symmetric(horizontal: 14),
              childrenPadding: const EdgeInsets.fromLTRB(14, 0, 14, 14),
              shape: const Border(),
              collapsedShape: const Border(),
              expandedCrossAxisAlignment: CrossAxisAlignment.start,
              children: [
                for (final (label, copy) in rules)
                  Padding(
                    padding: const EdgeInsets.only(top: 9),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      spacing: 3,
                      children: [
                        Text(
                          label,
                          style: const TextStyle(fontWeight: FontWeight.w700),
                        ),
                        Text(copy),
                      ],
                    ),
                  ),
              ],
            ),
          ),
      ],
    );
  }
}

class _OfferCard extends StatelessWidget {
  const _OfferCard({required this.plan});

  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) => CustomerCard(
    color: customerInk,
    padding: const EdgeInsets.all(20),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(
          plan.name.isEmpty ? 'Membership' : plan.name,
          style: const TextStyle(
            color: customerTint,
            fontWeight: FontWeight.w800,
          ),
        ),
        const SizedBox(height: 12),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Expanded(
              child: _OfferTerm(
                plan.validity == '1 year' ? 'Annual fee' : 'Membership fee',
                membershipAmountLabel(plan.pricePaise),
              ),
            ),
            if (plan.validity.isNotEmpty)
              Expanded(child: _OfferTerm('Validity', plan.validity)),
          ],
        ),
        const SizedBox(height: 16),
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: 10,
          children: [
            Expanded(
              child: _OfferTerm(
                'Minimum purchase',
                membershipAmountLabel(plan.minimumBillPaise),
              ),
            ),
            Expanded(
              child: _OfferTerm(
                'Maximum discount',
                discountLabel(plan.maximumDiscount),
              ),
            ),
          ],
        ),
        if (plan.rewards == null) ...[
          const SizedBox(height: 16),
          _OfferTerm('Starting discount', discountLabel(plan.startingDiscount)),
        ],
      ],
    ),
  );
}

class _OfferTerm extends StatelessWidget {
  const _OfferTerm(this.label, this.value);

  final String label, value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    spacing: 2,
    children: [
      Text(label, style: const TextStyle(fontSize: 12, color: customerTint)),
      Text(
        value,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 20,
          fontWeight: FontWeight.w800,
        ),
      ),
    ],
  );
}

class _OfferTierJourney extends StatelessWidget {
  const _OfferTierJourney({required this.plan});

  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) {
    const colors = [
      Color(0xFFC88751),
      Color(0xFF8599B1),
      Color(0xFFC5A044),
      Color(0xFF9A95BA),
    ];
    final visits = plan.tierVisits;
    final thresholds = visits == null
        ? null
        : [
            0,
            visits[0],
            visits[0] + visits[1],
            visits[0] + visits[1] + visits[2],
          ];
    String requirement(int index) {
      if (plan.rewards == null && thresholds != null) {
        return index == 0 ? 'On joining' : '${thresholds[index]} visits';
      }
      final lower = passportTierThresholds[index];
      if (lower > plan.maximumDiscount) return 'Unavailable';
      final next = index + 1 < passportTierThresholds.length
          ? passportTierThresholds[index + 1]
          : null;
      final upper = next != null && next <= plan.maximumDiscount
          ? '<${discountLabel(next)}'
          : discountLabel(plan.maximumDiscount);
      return lower == plan.maximumDiscount
          ? upper
          : '${discountLabel(lower).replaceAll('%', '')} to $upper';
    }

    return CustomerCard(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 10,
        children: [
          const Text('Tier journey', style: _offerSectionStyle),
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 6,
            children: [
              for (var index = 0; index < passportTierNames.length; index++)
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    spacing: 4,
                    children: [
                      Container(
                        height: 8,
                        decoration: BoxDecoration(
                          color: colors[index],
                          borderRadius: BorderRadius.circular(8),
                        ),
                      ),
                      Text(
                        passportTierNames[index],
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 12,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      Text(
                        requirement(index),
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          fontSize: 11,
                          color: customerMuted,
                        ),
                      ),
                    ],
                  ),
                ),
            ],
          ),
          Text(
            'Starts at ${passportTierNames.first}',
            textAlign: TextAlign.center,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ],
      ),
    );
  }
}

const _offerSectionStyle = TextStyle(
  color: customerMuted,
  fontSize: 13,
  fontWeight: FontWeight.w800,
);

class _OfferRewards extends StatelessWidget {
  const _OfferRewards({required this.rewards, required this.maximumDiscount});

  final MembershipRewards rewards;
  final double maximumDiscount;

  @override
  Widget build(BuildContext context) {
    final checkpoint = membershipAmountLabel(rewards.checkpointThreshold(1));
    final annualTarget = membershipAmountLabel(
      rewards.annualSpendingTargetPaise,
    );
    final evenCheckpoints =
        rewards.annualSpendingTargetPaise % MembershipRewards.steps == 0;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 9,
      children: [
        const Text('How to earn', style: _offerSectionStyle),
        CustomerCard(
          padding: const EdgeInsets.all(18),
          child: Column(
            spacing: 16,
            children: [
              _OfferRewardRow(
                title: 'Spend',
                value: '+${discountLabel(rewards.discount(1, 0))}',
                detail: evenCheckpoints
                    ? 'Unlock a discount at every $checkpoint in eligible spending, up to $annualTarget per year.'
                    : 'Reach your first checkpoint at $checkpoint in eligible spending. Your annual target is $annualTarget.',
              ),
              _OfferRewardRow(
                title: 'Visit once a month',
                value: '+${discountLabel(rewards.discount(0, 1))}',
                detail: 'One eligible visit each month advances your streak.',
              ),
              _OfferRewardRow(
                title: 'Top discount',
                value: discountLabel(maximumDiscount),
                detail: 'Your maximum discount on eligible purchases.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _OfferRewardRow extends StatelessWidget {
  const _OfferRewardRow({
    required this.title,
    required this.value,
    required this.detail,
  });

  final String title, value, detail;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      border: BorderDirectional(
        start: BorderSide(color: customerAccent, width: 4),
      ),
    ),
    child: Padding(
      padding: const EdgeInsetsDirectional.fromSTEB(12, 2, 0, 2),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        spacing: 4,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              Expanded(
                child: Text(
                  title,
                  style: const TextStyle(
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
              Flexible(
                child: Text(
                  value,
                  textAlign: TextAlign.end,
                  style: const TextStyle(
                    color: customerSuccess,
                    fontSize: 16,
                    fontWeight: FontWeight.w800,
                  ),
                ),
              ),
            ],
          ),
          Text(
            detail,
            style: const TextStyle(color: customerMuted, fontSize: 13),
          ),
        ],
      ),
    ),
  );
}

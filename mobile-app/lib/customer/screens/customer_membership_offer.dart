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
          'Each calendar month without a bill payment reduces your streak by one level. Your streak cannot drop below Level 0.',
        ),
        (
          'Loyalty Streak',
          'Your first bill payment each calendar month through Subberry advances your streak.',
        ),
        (
          'Spending checkpoints',
          'Spending checkpoints are based on verified amounts paid after refunds.',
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
        if (rewards != null)
          _OfferRewards(
            rewards: rewards,
            maximumDiscount: plan.maximumDiscount,
          ),
        if (rewards != null || visits != null) _OfferTierJourney(plan: plan),
        _OfferTerms(plan: plan),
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

class _OfferTerms extends StatelessWidget {
  const _OfferTerms({required this.plan});

  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (plan.name.isNotEmpty && plan.name.toLowerCase() != 'membership')
        Text(plan.name, style: _offerSectionStyle),
      if (plan.validity.isNotEmpty)
        CustomerLabelValue('Validity', plan.validity),
      CustomerLabelValue(
        'Minimum bill for a discount',
        membershipAmountLabel(plan.minimumBillPaise),
      ),
      if (plan.rewards == null) ...[
        CustomerLabelValue(
          'Starting discount',
          discountLabel(plan.startingDiscount),
        ),
        CustomerLabelValue(
          'Maximum discount',
          discountLabel(plan.maximumDiscount),
        ),
      ],
      if (plan.pricePaise > 0)
        const Text(
          'One-time payment. No automatic renewal.',
          style: TextStyle(color: customerMuted, fontSize: 12),
        ),
    ],
  );
}

class _OfferTierJourney extends StatelessWidget {
  const _OfferTierJourney({required this.plan});

  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) {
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
          ? 'under ${discountLabel(next)}'
          : discountLabel(plan.maximumDiscount);
      return lower == plan.maximumDiscount
          ? upper
          : '${discountLabel(lower).replaceAll('%', '')} to $upper';
    }

    final tiles = [
      for (var index = 0; index < passportTierNames.length; index++)
        Expanded(
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: _offerTierColors[index],
              borderRadius: BorderRadius.circular(customerControlRadius),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 10),
              child: Column(
                mainAxisAlignment: MainAxisAlignment.center,
                spacing: 2,
                children: [
                  Text(
                    passportTierNames[index],
                    textAlign: TextAlign.center,
                    style: const TextStyle(
                      color: customerInk,
                      fontSize: 13,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  Text(
                    requirement(index),
                    textAlign: TextAlign.center,
                    style: const TextStyle(fontSize: 11, color: customerMuted),
                  ),
                ],
              ),
            ),
          ),
        ),
    ];

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      spacing: 8,
      children: [
        Wrap(
          spacing: 8,
          runSpacing: 2,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: [
            const Text('Tier journey', style: _offerSectionStyle),
            Text(
              'Everyone starts at ${passportTierNames.first}',
              style: const TextStyle(color: customerMuted, fontSize: 12),
            ),
          ],
        ),
        LayoutBuilder(
          builder: (context, constraints) {
            const gap = 6.0;
            final tileWidth = MediaQuery.textScalerOf(context).scale(13) * 5;
            final available = constraints.maxWidth + gap;
            final columns = available >= 4 * (tileWidth + gap)
                ? 4
                : available >= 2 * (tileWidth + gap)
                ? 2
                : 1;
            return Column(
              spacing: gap,
              children: [
                for (var index = 0; index < tiles.length; index += columns)
                  IntrinsicHeight(
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      spacing: gap,
                      children: tiles.sublist(index, index + columns),
                    ),
                  ),
              ],
            );
          },
        ),
      ],
    );
  }
}

const _offerSectionStyle = TextStyle(
  color: customerInk,
  fontSize: 16,
  fontWeight: FontWeight.w800,
);

const _offerTierColors = [
  Color(0xFFE8C7A6),
  Color(0xFFDBE0E8),
  Color(0xFFF5D787),
  Color(0xFFCBE0EC),
];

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
      spacing: 10,
      children: [
        const Text(
          'How to earn',
          style: TextStyle(
            color: customerInk,
            fontSize: 24,
            fontWeight: FontWeight.w800,
          ),
        ),
        _OfferRewardRow(
          number: 1,
          title: 'Spend',
          value: '+${discountLabel(rewards.discount(1, 0))}',
          detail:
              '${evenCheckpoints ? 'Every' : 'First checkpoint'} $checkpoint '
              'in eligible spending\nAnnual target $annualTarget',
        ),
        _OfferRewardRow(
          number: 2,
          title: 'Pay a bill each month',
          value: '+${discountLabel(rewards.discount(0, 1))}',
          detail: 'Your first bill payment each month advances your streak.',
        ),
        _OfferRewardRow(
          number: 3,
          title: 'Top discount',
          value: discountLabel(maximumDiscount),
          detail: 'Your maximum discount on eligible purchases.',
        ),
      ],
    );
  }
}

class _OfferRewardRow extends StatelessWidget {
  const _OfferRewardRow({
    required this.number,
    required this.title,
    required this.value,
    required this.detail,
  });

  final int number;
  final String title, value, detail;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(customerRadius),
    ),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Row(
        spacing: 10,
        children: [
          ExcludeSemantics(
            child: Container(
              alignment: Alignment.center,
              constraints: const BoxConstraints(minWidth: 30, minHeight: 30),
              padding: const EdgeInsets.all(5),
              decoration: const BoxDecoration(
                color: customerInk,
                shape: BoxShape.circle,
              ),
              child: Text(
                '$number',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w800,
                ),
              ),
            ),
          ),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              spacing: 4,
              children: [
                Row(
                  mainAxisAlignment: MainAxisAlignment.spaceBetween,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  spacing: 8,
                  children: [
                    Expanded(child: Text(title, style: _offerSectionStyle)),
                    Flexible(
                      child: Text(
                        value,
                        textAlign: TextAlign.end,
                        style: const TextStyle(
                          color: Color(0xFFA85A10),
                          fontSize: 19,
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
        ],
      ),
    ),
  );
}

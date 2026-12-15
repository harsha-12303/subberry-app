import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../membership_reward_presentation.dart';
import '../customer_view_model.dart';
import '../models/customer_business.dart';
import '../models/customer_membership.dart';
import 'customer_components.dart';
import 'customer_membership_checkout_screen.dart';
import 'customer_membership_offer.dart';
import 'customer_membership_screens.dart';

class CustomerBusinessScreen extends StatelessWidget {
  const CustomerBusinessScreen({
    super.key,
    required this.model,
    required this.business,
    required this.onTab,
    this.onAskBusiness,
  });
  final CustomerViewModel model;
  final CustomerBusiness business;
  final ValueChanged<int> onTab;
  final VoidCallback? onAskBusiness;

  void _payBill(BuildContext context, CustomerMembership membership) {
    Navigator.push(
      context,
      customerRoute(
        context,
        CustomerPayBillScreen(model: model, membership: membership),
      ),
    );
  }

  Future<void> _open(BuildContext context, Uri uri) async {
    try {
      if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
    } catch (_) {
      // The same fallback applies when the device rejects the link.
    }
    if (context.mounted) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          content: Text('This action is unavailable on this device.'),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final business = model.catalogBusiness(this.business.id) ?? this.business;
      final memberships = model.activeFor(business);
      final offer = business.plans.firstOrNull;
      final showOffer = memberships.isEmpty && offer != null;
      final canSubscribe = memberships.isEmpty && model.membershipsConfirmed;
      final payMembership =
          memberships.length == 1 && memberships.single.plan.pricePaise != 0
          ? memberships.single
          : null;
      final directions = business.latitude != null && business.longitude != null
          ? '${business.latitude},${business.longitude}'
          : business.address;
      final hasContact =
          business.address.isNotEmpty ||
          business.city.isNotEmpty ||
          business.email.isNotEmpty ||
          business.openingHours.isNotEmpty ||
          business.branches.isNotEmpty;

      return Scaffold(
        backgroundColor: customerSurface,
        appBar: AppBar(
          title: Text(showOffer ? 'Membership details' : 'Business details'),
          titleTextStyle: showOffer
              ? Theme.of(context).textTheme.titleLarge
                    ?.copyWith(color: customerInk, fontWeight: FontWeight.w800)
              : null,
        ),
        body: SafeArea(
          bottom: payMembership == null && (!canSubscribe || offer == null),
          child: CustomerPageBody(
            children: [
              _BusinessProfile(
                business: business,
                activeMembership: memberships.isNotEmpty,
                showCover: !showOffer,
                onCall: business.phone.isEmpty
                    ? null
                    : () => _open(
                        context,
                        Uri(
                          scheme: 'tel',
                          path: business.phone.replaceAll(
                            RegExp(r'[^\d+]'),
                            '',
                          ),
                        ),
                      ),
                onDirections: directions.isEmpty
                    ? null
                    : () => _open(
                        context,
                        Uri.https('www.google.com', '/maps/search/', {
                          'api': '1',
                          'query': directions,
                        }),
                      ),
              ),
              if (onAskBusiness != null)
                OutlinedButton.icon(
                  onPressed: onAskBusiness,
                  icon: const Icon(Icons.forum_outlined),
                  label: const Text('Ask this business'),
                ),
              const SizedBox(height: 16),
              if (!showOffer) ...[
                CustomerHeader(switch (memberships.length) {
                  0 => 'Membership',
                  1 => 'Your membership',
                  _ => 'Your memberships',
                }, section: true),
                const SizedBox(height: 9),
              ],
              if (memberships.isNotEmpty)
                for (final membership in memberships) ...[
                  _MemberOverview(
                    membership: membership,
                    now: model.now,
                    onPassport: () => Navigator.push(
                      context,
                      customerRoute(
                        context,
                        ActiveMembershipScreen(
                          model: model,
                          membership: membership,
                        ),
                      ),
                    ),
                  ),
                  if (payMembership == null &&
                      membership.plan.pricePaise != 0) ...[
                    const SizedBox(height: 10),
                    FilledButton(
                      onPressed: () => _payBill(context, membership),
                      child: const Text('Pay Bill'),
                    ),
                  ],
                  if (membership != memberships.last)
                    const SizedBox(height: 18),
                ]
              else if (offer != null) ...[
                if (!canSubscribe) ...[
                  if (model.membershipError != null)
                    CustomerMessage(
                      icon: Icons.info_outline,
                      title: 'Could not check your membership',
                      actionLabel: 'Try again',
                      onAction: model.watchMemberships,
                    )
                  else
                    const CustomerMessage(
                      icon: Icons.schedule_outlined,
                      title: 'Checking your membership',
                    ),
                  const SizedBox(height: 10),
                ],
                CustomerMembershipOffer(plan: offer),
              ] else
                const CustomerCard(
                  child: Text('No membership is currently available.'),
                ),
              if (hasContact) ...[
                const SizedBox(height: 22),
                const CustomerHeader('Business information', section: true),
                const SizedBox(height: 9),
                CustomerCard(
                  child: Column(
                    children: [
                      if (business.address.isNotEmpty)
                        CustomerLabelValue('Address', business.address)
                      else if (business.city.isNotEmpty)
                        CustomerLabelValue('City', business.city),
                      if (business.email.isNotEmpty)
                        CustomerLabelValue('Email', business.email),
                      if (business.openingHours.isNotEmpty)
                        CustomerLabelValue(
                          'Opening hours',
                          business.openingHours.join('\n'),
                        ),
                      if (business.branches.isNotEmpty)
                        CustomerLabelValue(
                          'Branches',
                          business.branches.join('\n'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: memberships.isNotEmpty
            ? payMembership == null
                  ? null
                  : _MemberPayBar(onPay: () => _payBill(context, payMembership))
            : !canSubscribe || offer == null
            ? null
            : _SubscriptionBar(
                plan: offer,
                label: 'Join for ₹1',
                onPressed: () => Navigator.push(
                  context,
                  customerRoute(
                    context,
                    CustomerMembershipCheckoutScreen(
                      model: model,
                      business: business,
                      plan: offer,
                      onTab: onTab,
                    ),
                  ),
                ),
              ),
      );
    },
  );
}

class _SubscriptionBar extends StatelessWidget {
  const _SubscriptionBar({
    required this.plan,
    required this.label,
    this.onPressed,
  });
  final CustomerPlan plan;
  final String label;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: customerSurface,
      border: Border(top: BorderSide(color: customerLine)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          spacing: 8,
          children: [
            Text(
              'Membership fee: ${customerPlanPrice(plan, grouped: true)}',
              textAlign: TextAlign.center,
              style: const TextStyle(color: customerMuted, fontSize: 12),
            ),
            ConstrainedBox(
              constraints: const BoxConstraints(
                maxWidth: customerContentWidth - 40,
              ),
              child: SizedBox(
                width: double.infinity,
                child: FilledButton(onPressed: onPressed, child: Text(label)),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class _BusinessProfile extends StatelessWidget {
  const _BusinessProfile({
    required this.business,
    required this.activeMembership,
    required this.showCover,
    this.onCall,
    this.onDirections,
  });

  final CustomerBusiness business;
  final bool activeMembership;
  final bool showCover;
  final VoidCallback? onCall;
  final VoidCallback? onDirections;

  static final _contactButtonStyle = OutlinedButton.styleFrom(
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
    minimumSize: const Size(0, 36),
    tapTargetSize: MaterialTapTargetSize.padded,
  );

  @override
  Widget build(BuildContext context) => CustomerCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showCover && business.cover.isNotEmpty)
          Image.network(
            business.cover,
            cacheWidth: customerCoverCacheWidth(context),
            height: 144,
            fit: BoxFit.cover,
            frameBuilder: (context, child, frame, cached) =>
                frame == null && !cached ? const SizedBox.shrink() : child,
            errorBuilder: (_, _, _) => const SizedBox.shrink(),
          ),
        Padding(
          padding: const EdgeInsets.all(12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CustomerAvatar(
                    url: business.logo,
                    size: 42,
                    icon: customerCategoryIcon(business.category),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          business.name,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
                        if (activeMembership) ...[
                          const SizedBox(height: 5),
                          const CustomerActiveMembershipBadge(),
                        ],
                        if (business.category.isNotEmpty)
                          Text(
                            business.category,
                            style: const TextStyle(color: customerMuted),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  const Icon(
                    Icons.verified_rounded,
                    color: customerAction,
                    semanticLabel: 'Verified business',
                  ),
                ],
              ),
              if (business.about.isNotEmpty) ...[
                const SizedBox(height: 8),
                Text(business.about, style: const TextStyle(height: 1.45)),
              ],
              if (onCall != null || onDirections != null) ...[
                const SizedBox(height: 4),
                Row(
                  spacing: 8,
                  children: [
                    if (onCall != null)
                      Flexible(
                        child: OutlinedButton.icon(
                          style: _contactButtonStyle,
                          onPressed: onCall,
                          icon: const Icon(Icons.call_outlined, size: 16),
                          label: Text(business.phone),
                        ),
                      ),
                    if (onDirections != null)
                      Flexible(
                        child: OutlinedButton.icon(
                          style: _contactButtonStyle,
                          onPressed: onDirections,
                          icon: const Icon(Icons.directions_outlined, size: 16),
                          label: const Text('Get Directions'),
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      ],
    ),
  );
}

class _MemberPayBar extends StatelessWidget {
  const _MemberPayBar({required this.onPay});
  final VoidCallback onPay;
  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: const BoxDecoration(
      color: Colors.white,
      border: Border(top: BorderSide(color: customerLine)),
    ),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
        child: SizedBox(
          width: double.infinity,
          child: FilledButton(onPressed: onPay, child: const Text('Pay Bill')),
        ),
      ),
    ),
  );
}

class _MemberOverview extends StatelessWidget {
  const _MemberOverview({
    required this.membership,
    required this.now,
    required this.onPassport,
  });
  final CustomerMembership membership;
  final DateTime now;
  final VoidCallback onPassport;

  @override
  Widget build(BuildContext context) {
    final tier = membership.tierIndexAt(now);
    final plan = membership.plan;
    const names = ['Bronze', 'Silver', 'Gold', 'Platinum'];
    const colors = [
      Color(0xffebd0b6),
      Color(0xffdfe7ef),
      Color(0xfff6e5b4),
      Color(0xffe5dcf8),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.fromLTRB(16, 14, 16, 8),
          decoration: BoxDecoration(
            gradient: LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [
                Colors.white,
                tier == null
                    ? customerTint
                    : Color.lerp(Colors.white, colors[tier], .55)!,
              ],
            ),
            borderRadius: BorderRadius.circular(18),
            border: Border.all(
              color: tier == null ? customerLine : colors[tier],
            ),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    padding: const EdgeInsets.all(8),
                    decoration: BoxDecoration(
                      color: tier == null ? customerTint : colors[tier],
                      borderRadius: BorderRadius.circular(12),
                    ),
                    child: const Icon(
                      Icons.workspace_premium_outlined,
                      size: 20,
                      color: customerInk,
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          tier == null
                              ? 'Active membership'
                              : '${names[tier]} tier',
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (plan.name.isNotEmpty)
                          Text(
                            plan.name,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: const TextStyle(
                              color: customerMuted,
                              fontSize: 12,
                            ),
                          ),
                      ],
                    ),
                  ),
                  const SizedBox(width: 8),
                  Column(
                    crossAxisAlignment: CrossAxisAlignment.end,
                    children: [
                      Text(
                        discountLabel(membership.discountAt(now)),
                        style: const TextStyle(
                          fontSize: 23,
                          height: 1.05,
                          color: customerInk,
                          fontWeight: FontWeight.w800,
                        ),
                      ),
                      const Text(
                        'discount',
                        style: TextStyle(color: customerMuted, fontSize: 11),
                      ),
                    ],
                  ),
                ],
              ),
              const SizedBox(height: 14),
              Row(
                children: [
                  Expanded(
                    child: _MemberMetric(
                      label: 'Total savings',
                      value: moneyLabel(membership.savingsPaise),
                    ),
                  ),
                  Expanded(
                    child: _MemberMetric(
                      label: 'Qualifying visits',
                      value: '${membership.completedVisits}',
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 4),
              Align(
                alignment: Alignment.centerLeft,
                child: TextButton.icon(
                  onPressed: onPassport,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    foregroundColor: customerAction,
                  ),
                  icon: const Icon(Icons.card_membership_outlined, size: 17),
                  label: const Text('View Membership Passport'),
                ),
              ),
            ],
          ),
        ),
        if (plan.rewards != null) ...[
          const SizedBox(height: 10),
          CustomerRewardProgress(membership: membership, now: now),
        ],
        if (plan.tierVisits != null) ...[
          const SizedBox(height: 16),
          Row(
            children: [
              const Icon(loyaltyStreakIcon, size: 16),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  '$loyaltyStreakLabel tiers',
                  style: Theme.of(context).textTheme.titleSmall
                      ?.copyWith(fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ),
          const SizedBox(height: 8),
          LayoutBuilder(
            builder: (context, constraints) => Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < names.length; i++)
                  Container(
                    width: (constraints.maxWidth - 8) / 2,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 10,
                      vertical: 8,
                    ),
                    decoration: BoxDecoration(
                      color: i == tier
                          ? Color.lerp(Colors.white, colors[i], .55)
                          : Colors.white,
                      borderRadius: BorderRadius.circular(12),
                      border: Border.all(
                        color: i == tier ? colors[i] : customerLine,
                      ),
                    ),
                    child: Row(
                      children: [
                        Container(
                          width: 7,
                          height: 30,
                          decoration: BoxDecoration(
                            color: colors[i],
                            borderRadius: BorderRadius.circular(6),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                names[i],
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(
                                  fontSize: 12,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (tier != null)
                                Text(
                                  i == tier
                                      ? 'Current'
                                      : i > tier
                                      ? 'Locked'
                                      : 'Unlocked',
                                  style: const TextStyle(
                                    color: customerMuted,
                                    fontSize: 10,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        const SizedBox(width: 3),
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
                            fontSize: 13,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                      ],
                    ),
                  ),
              ],
            ),
          ),
        ],
        if (plan.minimumBillPaise > 0 || membership.expiry != null) ...[
          const SizedBox(height: 12),
          CustomerCard(
            child: Column(
              children: [
                if (plan.minimumBillPaise > 0)
                  CustomerLabelValue(
                    'Minimum eligible purchase',
                    moneyLabel(plan.minimumBillPaise),
                  ),
                if (membership.expiry != null)
                  CustomerLabelValue(
                    'Membership expiry',
                    dateLabel(context, membership.expiry),
                  ),
              ],
            ),
          ),
        ],
      ],
    );
  }
}

class _MemberMetric extends StatelessWidget {
  const _MemberMetric({required this.label, required this.value});
  final String label, value;
  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(value, style: const TextStyle(fontWeight: FontWeight.w800)),
      Text(label, style: const TextStyle(color: customerMuted, fontSize: 12)),
    ],
  );
}

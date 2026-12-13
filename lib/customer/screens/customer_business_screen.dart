import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../customer_view_model.dart';
import '../models/customer_business.dart';
import '../models/customer_membership.dart';
import 'customer_components.dart';
import 'customer_membership_checkout_screen.dart';
import 'customer_membership_screens.dart';

class CustomerBusinessScreen extends StatelessWidget {
  const CustomerBusinessScreen({
    super.key,
    required this.model,
    required this.business,
    required this.onTab,
  });
  final CustomerViewModel model;
  final CustomerBusiness business;
  final ValueChanged<int> onTab;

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
      final memberships = model.activeFor(business);
      final offer = business.plans.firstOrNull;
      final canSubscribe = memberships.isEmpty && model.membershipsConfirmed;
      final payMembership = memberships.length == 1 ? memberships.single : null;
      final directions = business.latitude != null && business.longitude != null
          ? '${business.latitude},${business.longitude}'
          : business.address;
      final hasContact =
          business.address.isNotEmpty ||
          business.city.isNotEmpty ||
          business.phone.isNotEmpty ||
          business.email.isNotEmpty ||
          business.openingHours.isNotEmpty;

      return Scaffold(
        appBar: AppBar(title: const Text('Business details')),
        body: SafeArea(
          bottom: payMembership == null && (!canSubscribe || offer == null),
          child: CustomerPageBody(
            children: [
              _BusinessProfile(
                business: business,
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
              const SizedBox(height: 22),
              CustomerHeader(switch (memberships.length) {
                0 => 'Membership',
                1 => 'Your membership',
                _ => 'Your memberships',
              }, section: true),
              const SizedBox(height: 9),
              if (memberships.isNotEmpty)
                for (final membership in memberships) ...[
                  MembershipBanner(
                    logo: membership.businessLogo,
                    business: business.name,
                    planName: membership.plan.name,
                    highlight: discountLabel(membership.discountAt(model.now)),
                    detail: 'Current discount',
                  ),
                  const SizedBox(height: 10),
                  ActiveMembershipSummary(record: membership, now: model.now),
                  const SizedBox(height: 10),
                  PlanRules(plan: membership.plan),
                  if (payMembership == null) ...[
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
                _MembershipOffer(plan: offer),
                const SizedBox(height: 10),
                PlanRules(plan: offer),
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
                      if (business.phone.isNotEmpty)
                        CustomerLabelValue('Phone', business.phone),
                      if (business.email.isNotEmpty)
                        CustomerLabelValue('Email', business.email),
                      if (business.openingHours.isNotEmpty)
                        CustomerLabelValue(
                          'Opening hours',
                          business.openingHours.join('\n'),
                        ),
                    ],
                  ),
                ),
              ],
            ],
          ),
        ),
        bottomNavigationBar: payMembership != null
            ? MembershipAction(
                label: 'Pay Bill',
                onPressed: () => _payBill(context, payMembership),
              )
            : !canSubscribe || offer == null
            ? null
            : MembershipAction(
                label: 'Subscribe Now',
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

class _BusinessProfile extends StatelessWidget {
  const _BusinessProfile({
    required this.business,
    this.onCall,
    this.onDirections,
  });

  final CustomerBusiness business;
  final VoidCallback? onCall;
  final VoidCallback? onDirections;

  @override
  Widget build(BuildContext context) => CustomerCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (business.cover.isNotEmpty)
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
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  CustomerAvatar(
                    url: business.logo,
                    size: 60,
                    icon: customerCategoryIcon(business.category),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          business.name,
                          style: Theme.of(context).textTheme.headlineSmall
                              ?.copyWith(fontWeight: FontWeight.w800),
                        ),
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
                const SizedBox(height: 12),
                Text(business.about, style: const TextStyle(height: 1.45)),
              ],
              if (onCall != null || onDirections != null) ...[
                const SizedBox(height: 12),
                Wrap(
                  spacing: 8,
                  runSpacing: 6,
                  children: [
                    if (onCall != null)
                      OutlinedButton.icon(
                        onPressed: onCall,
                        icon: const Icon(Icons.call_outlined, size: 17),
                        label: const Text('Call Business'),
                      ),
                    if (onDirections != null)
                      OutlinedButton.icon(
                        onPressed: onDirections,
                        icon: const Icon(Icons.directions_outlined, size: 17),
                        label: const Text('Get Directions'),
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

class _MembershipOffer extends StatelessWidget {
  const _MembershipOffer({required this.plan});

  final CustomerPlan plan;

  @override
  Widget build(BuildContext context) => CustomerCard(
    padding: EdgeInsets.zero,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        DecoratedBox(
          decoration: const BoxDecoration(gradient: customerGradient),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.name,
                        style: Theme.of(context).textTheme.titleMedium
                            ?.copyWith(
                              color: Colors.white,
                              fontWeight: FontWeight.w700,
                            ),
                      ),
                      const SizedBox(height: 6),
                      Wrap(
                        spacing: 9,
                        runSpacing: 4,
                        crossAxisAlignment: WrapCrossAlignment.center,
                        children: [
                          Text(
                            moneyLabel(plan.pricePaise),
                            style: Theme.of(context).textTheme.headlineSmall
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.w800,
                                ),
                          ),
                          if (plan.validity.isNotEmpty)
                            Text(
                              'Valid for ${plan.validity}',
                              style: const TextStyle(color: customerTint),
                            ),
                        ],
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 10),
                const Icon(Icons.card_membership_outlined, color: customerTint),
              ],
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              if (plan.description.isNotEmpty) ...[
                Text(plan.description, style: const TextStyle(height: 1.45)),
                const SizedBox(height: 14),
              ],
              Text(
                'Discount details',
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              const SizedBox(height: 4),
              CustomerLabelValue(
                'Starting discount',
                discountLabel(plan.startingDiscount),
              ),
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
                CustomerLabelValue(
                  'Maximum discount per bill',
                  moneyLabel(cap),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

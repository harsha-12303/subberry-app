import 'dart:async';

import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../core/membership_rewards.dart';
import '../../membership_reward_presentation.dart';
import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_module_components.dart';

class BusinessCustomersScreen extends StatefulWidget {
  const BusinessCustomersScreen({
    super.key,
    required this.businessId,
    required this.repository,
    this.membershipTier,
  });

  final String? businessId;
  final FirestoreRepository repository;
  final String? membershipTier;

  @override
  State<BusinessCustomersScreen> createState() =>
      _BusinessCustomersScreenState();
}

class _BusinessCustomersScreenState extends State<BusinessCustomersScreen> {
  final _searchController = TextEditingController();
  StreamSubscription<List<FirestoreDocument>>? _listener;
  StreamSubscription<List<FirestoreDocument>>? _loyaltyListener;
  List<FirestoreDocument> _customers = const [];
  List<FirestoreDocument> _loyaltyMembers = const [];
  bool _loading = true;
  String? _error;
  String? _customerError;
  String? _loyaltyError;

  @override
  void initState() {
    super.initState();
    _watchCustomers();
  }

  @override
  void didUpdateWidget(covariant BusinessCustomersScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) _watchCustomers();
  }

  @override
  void dispose() {
    unawaited(_listener?.cancel());
    unawaited(_loyaltyListener?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  void _watchCustomers() {
    unawaited(_listener?.cancel());
    unawaited(_loyaltyListener?.cancel());
    final id = widget.businessId;
    if (id == null || id.trim().isEmpty) {
      setState(() {
        _loading = false;
        _error = 'This account has no business workspace assigned.';
      });
      return;
    }
    setState(() {
      _loading = true;
      _error = null;
      _customerError = null;
      _loyaltyError = null;
      _customers = const [];
      _loyaltyMembers = const [];
    });
    final awaitingFirstValue = {'customers', 'loyalty'};
    void received(String source) {
      if (awaitingFirstValue.remove(source) && awaitingFirstValue.isEmpty) {
        setState(() => _loading = false);
      }
    }

    _listener = widget.repository
        .watchBusinessCustomers(id)
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _customers = records;
              _customerError = null;
              _error = _loyaltyError;
            });
            received('customers');
          },
          onError: (Object error) {
            if (!mounted) return;
            received('customers');
            setState(() {
              _loading = false;
              _customerError = 'Business customer records could not be loaded.';
              _error = _customerError;
            });
          },
        );
    _loyaltyListener = widget.repository
        .watchBusinessLoyaltyMembers(id)
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _loyaltyMembers = records;
              _loyaltyError = null;
              _error = _customerError;
            });
            received('loyalty');
          },
          onError: (Object error) {
            if (!mounted) return;
            received('loyalty');
            setState(() {
              _loading = false;
              _loyaltyError =
                  'Customer $loyaltyStreakLabel records could not be loaded.';
              _error = _loyaltyError;
            });
          },
        );
  }

  List<FirestoreDocument> _filteredCustomers(
    Map<String, Map<String, dynamic>> loyaltyById,
  ) {
    final query = _searchController.text.trim().toLowerCase();
    final tier = widget.membershipTier;
    final customers = {
      for (final member in _loyaltyMembers) member.id: member,
      for (final customer in _customers) customer.id: customer,
    };
    return customers.values
        .where((record) {
          if (tier != null &&
              !belongsToMembershipTier(loyaltyById[record.id], tier)) {
            return false;
          }
          if (query.isEmpty) return true;
          final values = [
            record.data['displayName'],
            record.data['name'],
            record.data['email'],
            record.data['phone'],
            record.data['phoneNumber'],
            record.id,
          ];
          return values.any(
            (value) =>
                value != null && value.toString().toLowerCase().contains(query),
          );
        })
        .toList(growable: false);
  }

  @override
  Widget build(BuildContext context) {
    final loyaltyById = {
      for (final member in _loyaltyMembers) member.id: member.data,
    };
    final customers = _filteredCustomers(loyaltyById);
    final tier = widget.membershipTier;
    return BusinessPageBody(
      children: [
        BusinessPageHeader(
          title: 'Customers',
          subtitle: tier == null ? null : '$tier Membership',
        ),
        const SizedBox(height: 14),
        TextField(
          controller: _searchController,
          onChanged: (_) => setState(() {}),
          decoration: businessInputDecoration(
            'Search customers',
            hint: 'Name, phone number or email',
            prefixIcon: const Icon(Icons.search_rounded),
          ),
        ),
        const SizedBox(height: 13),
        if (_loading && customers.isEmpty)
          const SkeletonRows(label: 'Loading customers', lines: 2),
        if (_error != null)
          Column(
            children: [
              BusinessEmptyState(
                title: customers.isEmpty
                    ? 'Customer data unavailable'
                    : 'Some customer data is unavailable',
                message: _error!,
              ),
              TextButton.icon(
                onPressed: _watchCustomers,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        if (customers.isEmpty && !_loading && _error == null)
          BusinessEmptyState(
            title: tier != null
                ? 'No customers match this tier'
                : _customers.isEmpty && _loyaltyMembers.isEmpty
                ? 'No business customers yet'
                : 'No customers match',
            message: tier != null
                ? 'Customers appear here when their verified purchases qualify for $tier Membership.'
                : _customers.isEmpty && _loyaltyMembers.isEmpty
                ? 'Customer summaries will appear here when the trusted backend populates this business workspace.'
                : 'Try a different name, phone number or email.',
          ),
        for (final customer in customers)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: _CustomerCard(
              customer: customer,
              loyalty: loyaltyById[customer.id],
              onTap: () =>
                  _showCustomerDetails(customer, loyaltyById[customer.id]),
            ),
          ),
      ],
    );
  }

  Future<void> _showCustomerDetails(
    FirestoreDocument customer,
    Map<String, dynamic>? loyalty,
  ) async {
    final data = customer.data;
    final displayName = (data['displayName'] ?? data['name'] ?? 'Customer')
        .toString();
    final businessId = widget.businessId;
    final purchaseHistory = businessId == null
        ? null
        : widget.repository.watchBusinessTransactions(
            businessId,
            customerId: customer.id,
          );
    final memberships = businessId == null
        ? null
        : widget.repository.watchBusinessSubscriptions(
            businessId,
            customerId: customer.id,
          );
    final savedStatus = _customerValue(
      data['membershipStatus'] ?? data['subscriptionStatus'],
    );
    final spendPaise = loyalty?['spendPaise'] ?? data['spendPaise'];
    final qualifyingSpend =
        loyalty?['qualifyingSpendInr'] ??
        loyalty?['spendInr'] ??
        data['qualifyingSpendInr'];
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      useSafeArea: true,
      builder: (context) => BusinessDetailSheet(
        title: displayName,
        child: SingleChildScrollView(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            mainAxisSize: MainAxisSize.min,
            children: [
              BusinessDetailRow('Email', _customerValue(data['email'])),
              BusinessDetailRow(
                'Phone',
                _customerValue(data['phone'] ?? data['phoneNumber']),
              ),
              StreamBuilder<List<FirestoreDocument>>(
                stream: memberships,
                builder: (context, snapshot) {
                  final now = DateTime.now();
                  final memberships = _customerMemberships(
                    snapshot.data ?? const [],
                    now,
                  );
                  final status = memberships.firstOrNull?.subscription
                      .statusAt(now)
                      .label;
                  return Column(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      BusinessDetailRow(
                        'Membership status',
                        snapshot.connectionState == ConnectionState.waiting
                            ? 'Loading…'
                            : status ??
                                  (snapshot.hasError
                                      ? 'Unavailable'
                                      : savedStatus),
                      ),
                      if (memberships.any(
                        (item) =>
                            item.data['loyaltyLevel'] != null ||
                            item.data['totalSpendingPaise'] != null,
                      ))
                        for (final item in memberships.where(
                          (item) =>
                              item.data['loyaltyLevel'] != null ||
                              item.data['totalSpendingPaise'] != null,
                        )) ...[
                          if (memberships.length > 1)
                            Text(item.subscription.plan),
                          BusinessDetailRow(
                            '$loyaltyStreakLabel tier',
                            _recordedLoyalty(item, now),
                          ),
                          BusinessDetailRow(
                            'Member spending',
                            _customerPaise(item.data['totalSpendingPaise']),
                          ),
                        ]
                      else ...[
                        BusinessDetailRow(
                          '$loyaltyStreakLabel tier',
                          _customerValue(
                            loyalty?['currentTier'] ??
                                loyalty?['tier'] ??
                                data['currentTier'],
                          ),
                        ),
                        BusinessDetailRow(
                          'Qualifying spend',
                          spendPaise is num
                              ? _customerPaise(spendPaise)
                              : _customerMoney(qualifyingSpend),
                        ),
                      ],
                    ],
                  );
                },
              ),
              const SizedBox(height: 12),
              Text(
                'Purchase history',
                style: Theme.of(context).textTheme.titleMedium,
              ),
              const SizedBox(height: 8),
              if (purchaseHistory == null)
                const Text('Business workspace is unavailable.')
              else
                StreamBuilder<List<FirestoreDocument>>(
                  stream: purchaseHistory,
                  builder: (context, snapshot) {
                    if (snapshot.hasError) {
                      return const Text(
                        'Purchase history is unavailable.',
                        style: TextStyle(color: SubberryColors.muted),
                      );
                    }
                    if (snapshot.connectionState == ConnectionState.waiting) {
                      return const SkeletonRows(
                        label: 'Loading purchase history',
                        card: false,
                      );
                    }
                    final transactions =
                        (snapshot.data ?? const [])
                            .map(
                              (item) => BusinessTransaction.fromFirestore(
                                id: item.id,
                                data: item.data,
                              ),
                            )
                            .toList()
                          ..sort(
                            (left, right) => right.date.compareTo(left.date),
                          );
                    if (transactions.isEmpty) {
                      return const Text(
                        'No transaction records are available.',
                        style: TextStyle(color: SubberryColors.muted),
                      );
                    }
                    return Column(
                      children: [
                        for (final transaction in transactions)
                          ListTile(
                            contentPadding: EdgeInsets.zero,
                            title: Text(
                              formatBusinessCurrency(transaction.amount),
                            ),
                            subtitle: Text(
                              '${transaction.status.label} · ${formatBusinessDate(transaction.date)}',
                            ),
                          ),
                      ],
                    );
                  },
                ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CustomerCard extends StatelessWidget {
  const _CustomerCard({
    required this.customer,
    required this.loyalty,
    required this.onTap,
  });

  final FirestoreDocument customer;
  final Map<String, dynamic>? loyalty;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final name =
        (customer.data['displayName'] ?? customer.data['name'] ?? 'Customer')
            .toString();
    final tier =
        loyalty?['currentTier'] ??
        loyalty?['tier'] ??
        customer.data['currentTier'];

    final status =
        customer.data['membershipStatus'] ??
        customer.data['subscriptionStatus'];
    final summary = [
      if (tier != null) 'Tier: $tier',
      if (status != null) status.toString(),
      if (tier == null && status == null)
        (customer.data['email'] ??
                customer.data['phone'] ??
                customer.data['phoneNumber'])
            ?.toString(),
    ].whereType<String>().where((value) => value.trim().isNotEmpty).join(' · ');
    return Card(
      clipBehavior: Clip.antiAlias,
      child: ListTile(
        title: Text(name, style: Theme.of(context).textTheme.titleMedium),
        subtitle: summary.isEmpty
            ? null
            : Text(
                summary,
                style: const TextStyle(color: SubberryColors.muted),
              ),
        trailing: const Icon(Icons.chevron_right_rounded),
        onTap: onTap,
      ),
    );
  }
}

typedef _CustomerMembership = ({
  BusinessSubscription subscription,
  Map<String, dynamic> data,
});

List<_CustomerMembership> _customerMemberships(
  List<FirestoreDocument> records,
  DateTime now,
) {
  final memberships =
      [
        for (final record in records)
          (
            subscription: BusinessSubscription.fromFirestore(
              id: record.id,
              data: record.data,
            ),
            data: record.data,
          ),
      ]..sort(
        (a, b) => b.subscription.startDate.compareTo(a.subscription.startDate),
      );
  final active = memberships
      .where(
        (item) => item.subscription.statusAt(now) == SubscriptionStatus.active,
      )
      .toList();
  return active.isEmpty ? memberships.take(1).toList() : active;
}

String _recordedLoyalty(_CustomerMembership item, DateTime now) {
  final level = item.data['loyaltyLevel'];
  if (level is! int) return _customerValue(item.data['currentTier']);
  final lastVisit = item.data['lastLoyaltyVisitMonth'];
  final start = item.subscription.startDate;
  final end = item.subscription.renewalDate;
  final calendarMonths = item.data['loyaltyCalendarMonths'] == true;
  final date =
      calendarMonths && end.millisecondsSinceEpoch > 0 && !now.isBefore(end)
      ? end.subtract(const Duration(microseconds: 1))
      : now;
  final current = lastVisit is int && start.millisecondsSinceEpoch > 0
      ? MembershipRewards.loyaltyAt(
          MembershipRewards.monthAt(
            start,
            date,
            calendarMonths: calendarMonths,
          ),
          level,
          lastVisit,
        )
      : level;
  return 'Level $current/${MembershipRewards.steps}';
}

String _customerPaise(Object? value) =>
    value is num ? formatBusinessCurrency(value / 100) : 'Not recorded';

String _customerValue(Object? value) =>
    value == null || value.toString().trim().isEmpty
    ? 'Not recorded'
    : value.toString();

String _customerMoney(Object? value) {
  if (value is! num) return 'Not recorded';
  return formatBusinessCurrency(value);
}

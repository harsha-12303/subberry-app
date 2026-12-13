import 'dart:async';

import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_customers_screen.dart';
import 'business_module_components.dart';

class BusinessSubscriptionsScreen extends StatefulWidget {
  const BusinessSubscriptionsScreen({
    super.key,
    required this.onSwitchToCustomer,
    required this.businessId,
    required this.canManage,
    this.canPublish = false,
    this.plansOnly = false,
    this.title = 'Subscriptions',
    this.showRenewalTimeline = false,
    this.membershipLevelsStream,
    required this.repository,
  });

  final VoidCallback onSwitchToCustomer;
  final String? businessId;
  final bool canManage;
  final bool canPublish;
  final bool plansOnly;
  final String title;
  final bool showRenewalTimeline;
  final Stream<Map<String, dynamic>?>? membershipLevelsStream;
  final FirestoreRepository repository;

  @override
  State<BusinessSubscriptionsScreen> createState() =>
      _BusinessSubscriptionsScreenState();
}

class _BusinessSubscriptionsScreenState
    extends State<BusinessSubscriptionsScreen> {
  final _searchController = TextEditingController();
  StreamSubscription<List<FirestoreDocument>>? _subscriptionsListener;
  StreamSubscription<List<FirestoreDocument>>? _plansListener;
  List<BusinessSubscription> _subscriptions = const [];
  List<BusinessMembershipPlan> _plans = const [];
  int? _memberCount;
  FirestoreRepository get _repository => widget.repository;
  late final _standardLevels =
      widget.membershipLevelsStream ??
      _repository.watchStandardMembershipLevels();
  bool _loading = true;
  bool _plansLoading = true;
  bool _membershipCreated = false;
  String? _loadError;
  String? _subscriptionsError;
  String? _plansError;
  String _statusFilter = 'All';
  String _planFilter = 'All';

  bool get _hasMembership => _membershipCreated || _plans.isNotEmpty;
  bool get _canCreateMembership =>
      widget.canManage &&
      widget.businessId?.isNotEmpty == true &&
      !_plansLoading &&
      _plansError == null &&
      !_hasMembership;

  @override
  void initState() {
    super.initState();
    _loadBusinessData();
  }

  @override
  void didUpdateWidget(covariant BusinessSubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId) {
      _membershipCreated = false;
      _loadBusinessData();
    }
  }

  @override
  void dispose() {
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_plansListener?.cancel());
    _searchController.dispose();
    super.dispose();
  }

  void _loadBusinessData() {
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_plansListener?.cancel());
    final businessId = widget.businessId;
    setState(() {
      _subscriptions = const [];
      _plans = const [];
      _memberCount = null;
      _loading = true;
      _plansLoading = true;
      _loadError = null;
      _subscriptionsError = null;
      _plansError = null;
    });
    if (businessId == null || businessId.isEmpty) {
      setState(() {
        _loading = false;
        _loadError = 'This account has no business workspace assigned.';
      });
      return;
    }

    final awaitingFirstValue = {'subscriptions', 'plans'};
    void receivedFirstValue(String source) {
      if (awaitingFirstValue.remove(source) && awaitingFirstValue.isEmpty) {
        setState(() => _loading = false);
      }
    }

    _subscriptionsListener = _repository
        .watchBusinessSubscriptions(businessId)
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _memberCount = {
                for (final record in records)
                  record.data['customerId']?.toString() ?? record.id,
              }.length;
              _subscriptions = records
                  .map(
                    (record) => BusinessSubscription.fromFirestore(
                      id: record.id,
                      data: record.data,
                    ),
                  )
                  .toList(growable: false);
              _subscriptionsError = null;
              _loadError = _plansError;
            });
            receivedFirstValue('subscriptions');
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _subscriptionsError = 'Membership records could not be loaded.';
              _loadError = _subscriptionsError;
            });
          },
        );
    _plansListener = _repository
        .watchBusinessPlans(businessId, includePurchaseMemberships: true)
        .listen(
          (records) {
            if (!mounted) return;
            setState(() {
              _plans = records
                  .map(
                    (record) => BusinessMembershipPlan.fromFirestore(
                      id: record.id,
                      data: record.data,
                    ),
                  )
                  .toList(growable: false);
              _plansLoading = false;
              _plansError = null;
              _loadError = _subscriptionsError;
            });
            receivedFirstValue('plans');
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _plansLoading = false;
              _plansError = 'Membership plans could not be loaded.';
              _loadError = _plansError;
            });
          },
        );
  }

  List<BusinessSubscription> get _filteredSubscriptions {
    final query = _searchController.text.trim().toLowerCase();
    final filtered = _subscriptions.where((subscription) {
      final matchesQuery =
          query.isEmpty ||
          subscription.id.toLowerCase().contains(query) ||
          subscription.customer.toLowerCase().contains(query) ||
          subscription.business.toLowerCase().contains(query);
      final matchesStatus =
          _statusFilter == 'All' || subscription.status.label == _statusFilter;
      final matchesPlan =
          _planFilter == 'All' || subscription.plan == _planFilter;
      final hasRenewalDate =
          subscription.renewalDate.millisecondsSinceEpoch > 0;
      return matchesQuery &&
          matchesStatus &&
          matchesPlan &&
          (!widget.showRenewalTimeline || hasRenewalDate);
    }).toList();
    if (widget.showRenewalTimeline) {
      final now = DateTime.now();
      filtered.sort((left, right) {
        final leftPast = left.renewalDate.isBefore(now);
        final rightPast = right.renewalDate.isBefore(now);
        if (leftPast != rightPast) return leftPast ? 1 : -1;
        return leftPast
            ? right.renewalDate.compareTo(left.renewalDate)
            : left.renewalDate.compareTo(right.renewalDate);
      });
    }
    return filtered;
  }

  @override
  Widget build(BuildContext context) {
    if (widget.plansOnly) return _buildPlansPage(context);
    if (!_loading && _loadError != null) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              BusinessEmptyState(
                title: 'Business memberships unavailable',
                message: _loadError!,
              ),
              TextButton.icon(
                onPressed: _loadBusinessData,
                icon: const Icon(Icons.refresh_rounded),
                label: const Text('Retry'),
              ),
            ],
          ),
        ),
      );
    }
    final filtered = _filteredSubscriptions;
    return SingleChildScrollView(
      physics: const BouncingScrollPhysics(),
      padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          BusinessPageHeader(
            title: widget.title,
            subtitle: widget.showRenewalTimeline
                ? 'Upcoming renewal and expiry dates appear first'
                : 'Business memberships from verified records',
            onSwitchToCustomer: widget.onSwitchToCustomer,
            actions: widget.canManage
                ? [
                    IconButton(
                      tooltip: 'Manage plans',
                      onPressed: _managePlans,
                      icon: const Icon(Icons.tune_rounded),
                      color: SubberryColors.action,
                    ),
                  ]
                : const [],
          ),
          const SizedBox(height: 18),
          BusinessMetricGrid(
            loadingLabel: _loading ? 'Loading membership metrics' : null,
            metrics: [
              BusinessMetric(
                'Total memberships',
                '${_subscriptions.length}',
                Icons.card_membership_rounded,
              ),
              BusinessMetric(
                'Active memberships',
                '${_subscriptions.where((item) => item.status == SubscriptionStatus.active).length}',
                Icons.card_membership_rounded,
              ),
              BusinessMetric(
                'Cancelled',
                '${_subscriptions.where((item) => item.status == SubscriptionStatus.cancelled).length}',
                Icons.event_busy_rounded,
              ),
              BusinessMetric(
                'Expired',
                '${_subscriptions.where((item) => item.status == SubscriptionStatus.expired).length}',
                Icons.schedule_rounded,
              ),
            ],
          ),
          const SizedBox(height: 22),
          BusinessSectionHeading(
            title: 'Memberships',
            subtitle: _loading
                ? null
                : '${filtered.length} business membership records',
            action: widget.canManage ? 'Plans' : null,
            onAction: widget.canManage ? _managePlans : null,
          ),
          const SizedBox(height: 11),
          TextField(
            controller: _searchController,
            onChanged: (_) => setState(() {}),
            decoration: businessInputDecoration(
              'Search customer or business',
              hint: 'Name, business or subscription ID',
              prefixIcon: const Icon(Icons.search_rounded),
            ),
          ),
          const SizedBox(height: 9),
          Row(
            children: [
              Expanded(
                child: _filterDropdown(
                  label: 'Status',
                  value: _statusFilter,
                  values: [
                    'All',
                    for (final status in SubscriptionStatus.values)
                      status.label,
                  ],
                  onChanged: (value) =>
                      setState(() => _statusFilter = value ?? 'All'),
                ),
              ),
              const SizedBox(width: 9),
              Expanded(
                child: _filterDropdown(
                  label: 'Plan',
                  value: _planFilter,
                  values: [
                    'All',
                    for (final plan in _plans)
                      if (!plan.isPurchaseMembership) plan.name,
                  ],
                  onChanged: (value) =>
                      setState(() => _planFilter = value ?? 'All'),
                ),
              ),
            ],
          ),
          const SizedBox(height: 13),
          if (_loading)
            const SkeletonRows(label: 'Loading business memberships', lines: 3)
          else if (filtered.isEmpty)
            const BusinessEmptyState(
              title: 'No subscriptions found',
              message: 'No records match these filters. Business customer memberships appear here after backend verification.',
            )
          else
            for (final subscription in filtered)
              Padding(
                padding: const EdgeInsets.only(bottom: 10),
                child: _SubscriptionCard(
                  subscription: subscription,
                  onTap: () => _showSubscriptionDetails(subscription),
                ),
              ),
        ],
      ),
    );
  }

  Widget _buildPlansPage(BuildContext context) => BusinessPageBody(
    children: [
      const BusinessPageHeader(title: 'Membership plans'),
      const SizedBox(height: 14),
      _MemberTotal(count: _memberCount, onTrack: _showPlansTracking),
      if (!widget.canPublish) ...[
        const SizedBox(height: 12),
        const Text(
          'Complete bank account verification to publish plans. You can save drafts now.',
          style: TextStyle(color: SubberryColors.muted),
        ),
      ],
      if (widget.businessId?.isNotEmpty == true) ...[
        const SizedBox(height: 16),
        if (_plansLoading)
          const SkeletonRows(
            label: 'Loading membership plans',
            count: 1,
            lines: 4,
          )
        else if (_plansError != null) ...[
          Text(_plansError!),
          TextButton(onPressed: _loadBusinessData, child: const Text('Retry')),
        ] else if (!_hasMembership)
          const BusinessEmptyState(
            title: 'No memberships yet',
            message: 'Create your business membership to get started.',
          ),
        if (_plans.isNotEmpty) ...[
          BusinessSectionHeading(
            title: _plans.length == 1 ? 'Your membership' : 'Your memberships',
          ),
          const SizedBox(height: 10),
        ],
        for (final plan in _plans)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: _AnnualMembershipCard(
              plan: widget.canPublish ? plan : plan.copyWith(enabled: false),
              onEdit: widget.canManage
                  ? () => _openMembershipEditor(plan)
                  : null,
              onViewDetails: () => _showPurchasePlanDetails(plan),
            ),
          ),
        if (widget.canManage) ...[
          const SizedBox(height: 8),
          FilledButton(
            onPressed: _canCreateMembership ? _showCreateMembership : null,
            child: const Text('Create membership'),
          ),
          if (_hasMembership) ...[
            const SizedBox(height: 6),
            const Text(
              'Each business can create one membership.',
              textAlign: TextAlign.center,
              style: TextStyle(color: SubberryColors.muted, fontSize: 12),
            ),
          ],
        ],
      ],
    ],
  );

  Future<void> _showCreateMembership([BusinessMembershipPlan? plan]) async {
    final businessId = widget.businessId;
    if (!widget.canManage ||
        businessId == null ||
        businessId.isEmpty ||
        (plan == null && !_canCreateMembership)) {
      return;
    }
    final repository = _repository;
    ScaffoldMessenger.maybeOf(context)?.removeCurrentSnackBar();
    final saved = await Navigator.of(context).push<bool>(
      businessPageRoute<bool>(
        (_) => _CreateMembershipForm(
          plan: plan,
          canPublish: widget.canPublish,
          onSave: (membership) => plan == null
              ? repository.createBusinessMembership(
                  businessId: businessId,
                  plan: membership,
                )
              : repository.saveBusinessPlan(
                  businessId: businessId,
                  planId: plan.id,
                  plan: membership,
                ),
        ),
      ),
    );
    if (!mounted || saved != true || widget.businessId != businessId) return;
    if (plan == null) setState(() => _membershipCreated = true);
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          !widget.canPublish
              ? 'Membership draft saved.'
              : plan == null
              ? 'Membership created.'
              : 'Membership updated.',
        ),
      ),
    );
  }

  Future<void> _showPurchasePlanDetails(BusinessMembershipPlan plan) =>
      showMembershipPlanPreview(context, plan);

  Future<void> _openMembershipEditor(BusinessMembershipPlan plan) =>
      plan.isPurchaseMembership ? _showCreateMembership(plan) : _editPlan(plan);

  void _showPlansTracking() {
    final businessId = widget.businessId;
    final levels = _standardLevels;
    Navigator.of(context).push(
      businessPageRoute<void>(
        (context) => Scaffold(
          appBar: AppBar(title: const Text('Plans tracking')),
          body: SafeArea(
            child: SingleChildScrollView(
              padding: const EdgeInsets.fromLTRB(20, 10, 20, 30),
              child: StreamBuilder<Map<String, dynamic>?>(
                stream: levels,
                builder: (context, snapshot) => _ConfiguredMembershipLevels(
                  businessId: businessId,
                  repository: _repository,
                  levels: snapshot.data?['levels'],
                  loading: snapshot.connectionState == ConnectionState.waiting,
                  unavailable: snapshot.hasError,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _filterDropdown({
    required String label,
    required String value,
    required List<String> values,
    required ValueChanged<String?> onChanged,
  }) => DropdownButtonFormField<String>(
    initialValue: value,
    isExpanded: true,
    decoration: businessInputDecoration(label),
    items: [
      for (final item in values)
        DropdownMenuItem(
          value: item,
          child: Text(item, overflow: TextOverflow.ellipsis),
        ),
    ],
    onChanged: onChanged,
  );

  Future<void> _showSubscriptionDetails(
    BusinessSubscription subscription,
  ) async {
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                subscription.customer,
                style: Theme.of(sheetContext).textTheme.headlineMedium,
              ),
              const SizedBox(height: 5),
              Text(
                '${subscription.id} · ${subscription.business}',
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 12,
                ),
              ),
              const SizedBox(height: 15),
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subscription.plan,
                      style: Theme.of(sheetContext).textTheme.titleMedium,
                    ),
                  ),
                  BusinessStatusBadge(label: subscription.status.label),
                ],
              ),
              const SizedBox(height: 16),
              _DetailRow(
                label: 'Membership price',
                value: formatBusinessCurrency(subscription.price),
              ),
              _DetailRow(
                label: 'Billing period',
                value: subscription.billingPeriod,
              ),
              _DetailRow(
                label: 'Started',
                value: formatBusinessDate(subscription.startDate),
              ),
              _DetailRow(
                label: 'Next renewal',
                value: formatBusinessDate(subscription.renewalDate),
              ),
              _DetailRow(
                label: 'Cancellation',
                value: subscription.cancellationDate == null
                    ? 'No cancellation scheduled'
                    : formatBusinessDate(subscription.cancellationDate!),
              ),
              const SizedBox(height: 15),
              const Text(
                'Membership and payment status are managed by the verified backend.',
                style: TextStyle(color: SubberryColors.muted, fontSize: 11),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _managePlans() async {
    if (!widget.canManage || widget.businessId?.isNotEmpty != true) return;
    await showModalBottomSheet<void>(
      context: context,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (sheetContext) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      'Membership plans',
                      style: Theme.of(sheetContext).textTheme.titleLarge,
                    ),
                  ),
                  FilledButton.icon(
                    onPressed: _canCreateMembership
                        ? () {
                            Navigator.pop(sheetContext);
                            _showCreateMembership();
                          }
                        : null,
                    icon: const Icon(Icons.add_rounded),
                    label: const Text('Create membership'),
                  ),
                ],
              ),
              const SizedBox(height: 12),
              for (final plan in _plans)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text(plan.name),
                  subtitle: Text(_purchaseDetails(plan).join('\n')),
                  trailing: IconButton(
                    tooltip: 'Edit ${plan.name}',
                    onPressed: () {
                      Navigator.pop(sheetContext);
                      _openMembershipEditor(plan);
                    },
                    icon: const Icon(Icons.edit_outlined),
                  ),
                ),
            ],
          ),
        ),
      ),
    );
  }

  Future<void> _editPlan(BusinessMembershipPlan plan) async {
    final businessId = widget.businessId;
    if (!widget.canManage || businessId == null || businessId.isEmpty) return;
    final result = await showModalBottomSheet<BusinessMembershipPlan>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.canvas,
      builder: (_) =>
          _MembershipPlanForm(plan: plan, canPublish: widget.canPublish),
    );
    if (result == null || !mounted || widget.businessId != businessId) return;
    try {
      await _repository.saveBusinessPlan(
        businessId: businessId,
        planId: plan.id,
        plan: result,
      );
      if (mounted && _planFilter == plan.name) {
        setState(() => _planFilter = result.name);
      }
    } on Object catch (error, stackTrace) {
      FlutterError.reportError(
        FlutterErrorDetails(
          exception: error,
          stack: stackTrace,
          library: 'Subberry business plan save',
        ),
      );
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Plan could not be saved. Check your business access and try again.',
            ),
          ),
        );
      }
    }
  }
}

const _membershipGreen = SubberryColors.action;
const _membershipMint = SubberryColors.selection;

class _MemberTotal extends StatelessWidget {
  const _MemberTotal({required this.count, required this.onTrack});

  final int? count;
  final VoidCallback onTrack;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    final total = count;
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: SubberryStyles.card,
      child: Row(
        children: [
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'Total members',
                  style: TextStyle(color: SubberryColors.muted),
                ),
                const SizedBox(height: 4),
                Text(
                  total == null
                      ? '—'
                      : MaterialLocalizations.of(context).formatDecimal(total),
                  style: textTheme.titleLarge,
                ),
              ],
            ),
          ),
          const SizedBox(width: 8),
          Flexible(
            child: OutlinedButton(
              onPressed: onTrack,
              child: const Text('Plans tracking', textAlign: TextAlign.center),
            ),
          ),
        ],
      ),
    );
  }
}

class _AnnualMembershipCard extends StatelessWidget {
  const _AnnualMembershipCard({
    required this.plan,
    required this.onViewDetails,
    this.onEdit,
  });

  final BusinessMembershipPlan plan;
  final VoidCallback onViewDetails;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final terms = plan.discountTerms;
    if (terms == null) {
      return _LegacyPurchaseMembershipCard(
        plan: plan,
        onViewDetails: onViewDetails,
        onEdit: onEdit,
      );
    }

    final duration = _durationLabel(terms.validity);
    final purchases = terms.qualifyingPurchasesPerIncrease;
    final progression = purchases == 1
        ? 'per purchase'
        : 'every $purchases purchases';
    final details = [
      BusinessDetailRow(
        'Discount range',
        '${_percent(terms.startingDiscountPercent)}% – ${_percent(terms.maximumDiscountPercent)}%',
      ),
      BusinessDetailRow('Minimum bill', '₹${_rupees(terms.minimumBillPaise)}'),
      BusinessDetailRow(
        'Reward progression',
        '+${_percent(terms.discountIncreasePercent)}% $progression',
      ),
      BusinessDetailRow(
        'Inactivity rule',
        '−${_percent(terms.discountDecreasePercent)}% after ${terms.inactivityPeriodDays} days',
      ),
    ];
    return Card(
      color: SubberryColors.plan,
      clipBehavior: Clip.antiAlias,
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        plan.name,
                        style: Theme.of(context).textTheme.titleLarge,
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '₹${_rupees(terms.basePricePaise)} / $duration',
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                BusinessStatusBadge(
                  label: plan.enabled ? 'Available' : 'Draft',
                ),
              ],
            ),
            const SizedBox(height: 12),
            for (final detail in details) ...[const Divider(height: 1), detail],
            const SizedBox(height: 8),
            Align(
              alignment: Alignment.centerRight,
              child: Wrap(
                spacing: 8,
                runSpacing: 8,
                alignment: WrapAlignment.end,
                children: [
                  OutlinedButton(
                    onPressed: onViewDetails,
                    child: const Text('View details'),
                  ),
                  if (onEdit != null)
                    FilledButton(onPressed: onEdit, child: const Text('Edit')),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _AnnualPlanMetric extends StatelessWidget {
  const _AnnualPlanMetric({
    required this.icon,
    required this.value,
    required this.label,
    required this.color,
  });

  final IconData icon;
  final String value;
  final String label;
  final Color color;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 112),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 10),
    decoration: BoxDecoration(
      color: color,
      borderRadius: const BorderRadius.all(
        Radius.circular(SubberryStyles.controlRadius),
      ),
    ),
    child: Column(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Icon(icon, size: 21, color: SubberryColors.action),
        const SizedBox(height: 7),
        Text(
          value,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: SubberryColors.ink,
            fontSize: 13,
            fontWeight: FontWeight.w700,
            height: 1.1,
          ),
        ),
        const SizedBox(height: 4),
        Text(
          label,
          textAlign: TextAlign.center,
          style: const TextStyle(
            color: SubberryColors.muted,
            fontSize: 10,
            height: 1.1,
          ),
        ),
      ],
    ),
  );
}

class _AnnualPlanLine extends StatelessWidget {
  const _AnnualPlanLine({
    required this.icon,
    required this.text,
    this.color = SubberryColors.ink,
  });

  final IconData icon;
  final String text;
  final Color color;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.only(bottom: 11),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 20, color: color),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            text,
            style: TextStyle(color: color, fontSize: 14, height: 1.32),
          ),
        ),
      ],
    ),
  );
}

class _LegacyPurchaseMembershipCard extends StatelessWidget {
  const _LegacyPurchaseMembershipCard({
    required this.plan,
    required this.onViewDetails,
    this.onEdit,
  });

  final BusinessMembershipPlan plan;
  final VoidCallback onViewDetails;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    Text(
                      plan.isPurchaseMembership
                          ? 'Annual Membership'
                          : plan.billingPeriod,
                      style: const TextStyle(color: SubberryColors.muted),
                    ),
                  ],
                ),
              ),
              BusinessStatusBadge(
                label: plan.enabled ? 'Available' : 'Unavailable',
              ),
            ],
          ),
          const SizedBox(height: 14),
          for (final detail in _purchaseDetails(plan))
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Text(detail),
            ),
          const Divider(height: 20),
          Row(
            children: [
              if (onEdit != null)
                TextButton.icon(
                  onPressed: onEdit,
                  icon: const Icon(Icons.edit_outlined),
                  label: const Text('Edit'),
                ),
              const Spacer(),
              TextButton.icon(
                onPressed: onViewDetails,
                icon: const Icon(Icons.visibility_outlined),
                label: const Text('View details'),
              ),
            ],
          ),
        ],
      ),
    ),
  );
}

typedef _MembershipTier = ({String name, int min, int? max, int discount});

String _purchaseRange(_MembershipTier tier) => tier.max == null
    ? '${tier.min}+ purchases'
    : '${tier.min}-${tier.max} purchases';

class _ConfiguredMembershipLevels extends StatelessWidget {
  const _ConfiguredMembershipLevels({
    required this.businessId,
    required this.levels,
    required this.repository,
    required this.loading,
    required this.unavailable,
  });

  final String? businessId;
  final Object? levels;
  final FirestoreRepository repository;
  final bool loading;
  final bool unavailable;

  @override
  Widget build(BuildContext context) {
    final records = levels;
    final tiers = <_MembershipTier>[
      if (records is List)
        for (final entry in records)
          if (entry
              case {
                'name': final String name,
                'minimumPurchases': final int min,
                'maximumPurchases': final int? max,
                'discountPercent': final int discount,
              }
              when name.trim().isNotEmpty &&
                  min >= 0 &&
                  (max == null || max >= min) &&
                  discount >= 0 &&
                  discount <= 100)
            (name: name, min: min, max: max, discount: discount),
    ]..sort((left, right) => left.min.compareTo(right.min));
    if (tiers.isEmpty) {
      if (loading) {
        return const SkeletonRows(
          label: 'Loading membership levels',
          leadingSize: 40,
        );
      }
      return Text(
        unavailable
            ? 'Membership levels could not be loaded.'
            : 'No membership levels are configured.',
        style: Theme.of(context).textTheme.bodySmall,
      );
    }
    return Column(
      children: [
        for (final (index, tier) in tiers.indexed)
          _MembershipDisclosure(
            key: ValueKey((businessId, tier.name)),
            title: '${tier.name} Membership',
            subtitle: Text(_purchaseRange(tier)),
            maintainState: false,
            leading: CircleAvatar(
              backgroundColor: _membershipMint,
              child: Icon(switch (tier.name.toLowerCase()) {
                'basic' => Icons.star_border_rounded,
                'gold' => Icons.emoji_events_outlined,
                'diamond' => Icons.diamond_outlined,
                _ => Icons.workspace_premium_outlined,
              }, color: _membershipGreen),
            ),
            badge: Container(
              decoration: BoxDecoration(
                color: _membershipMint,
                borderRadius: BorderRadius.circular(20),
              ),
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
              child: Text(
                '${tier.discount}%',
                style: const TextStyle(
                  color: _membershipGreen,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
            buildContent: (_) => _MembershipTierDetails(
              businessId: businessId,
              repository: repository,
              tier: tier,
              nextTier: index + 1 < tiers.length ? tiers[index + 1] : null,
            ),
          ),
      ],
    );
  }
}

class _MembershipTierDetails extends StatefulWidget {
  const _MembershipTierDetails({
    required this.businessId,
    required this.tier,
    required this.repository,
    required this.nextTier,
  });

  final String? businessId;
  final _MembershipTier tier;
  final FirestoreRepository repository;
  final _MembershipTier? nextTier;

  @override
  State<_MembershipTierDetails> createState() => _MembershipTierDetailsState();
}

class _MembershipTierDetailsState extends State<_MembershipTierDetails> {
  late final _members = widget.businessId == null
      ? null
      : widget.repository.watchBusinessLoyaltyMembers(widget.businessId!);

  String _memberName(FirestoreDocument member) =>
      (member.data['displayName'] ?? member.data['customerName'] ?? 'Customer')
          .toString();

  Widget _recordList(
    AsyncSnapshot<List<FirestoreDocument>> snapshot,
    List<Widget> rows,
    String emptyMessage,
  ) {
    if (snapshot.connectionState == ConnectionState.waiting) {
      return const SkeletonRows(
        label: 'Loading membership records',
        card: false,
      );
    }
    if (snapshot.hasError || snapshot.connectionState == ConnectionState.none) {
      return const ListTile(title: Text('Records are unavailable.'));
    }
    return rows.isEmpty
        ? ListTile(title: Text(emptyMessage))
        : Column(children: rows);
  }

  Widget _purchaseTracking(
    AsyncSnapshot<List<FirestoreDocument>> snapshot,
    List<FirestoreDocument> members,
  ) => _recordList(snapshot, [
    for (final member in members)
      ListTile(
        title: Text(_memberName(member)),
        subtitle: Text(switch (member.data['verifiedPurchaseCount']) {
          final int count =>
            '$count verified ${count == 1 ? 'purchase' : 'purchases'}',
          _ => 'Verified purchase count unavailable',
        }),
      ),
  ], 'No members with purchase records in this level.');

  @override
  Widget build(BuildContext context) {
    final tier = widget.tier;
    final nextTier = widget.nextTier;
    return StreamBuilder<List<FirestoreDocument>>(
      stream: _members,
      builder: (context, snapshot) {
        final records = snapshot.data;
        final members = [
          for (final member in records ?? const <FirestoreDocument>[])
            if (belongsToMembershipTier(member.data, tier.name)) member,
        ];
        return Padding(
          padding: const EdgeInsets.fromLTRB(12, 0, 12, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Card(
                margin: EdgeInsets.zero,
                child: Column(
                  children: [
                    ListTile(
                      title: const Text('Discount'),
                      trailing: Text('${tier.discount}%'),
                    ),
                    ListTile(
                      title: const Text('Purchase range'),
                      trailing: Text(_purchaseRange(tier)),
                    ),
                    ListTile(
                      title: const Text('Total members'),
                      trailing: Text(
                        records == null
                            ? '-'
                            : MaterialLocalizations.of(context)
                                  .formatDecimal(members.length),
                      ),
                    ),
                  ],
                ),
              ),
              const SizedBox(height: 16),
              FilledButton.icon(
                onPressed: widget.businessId == null
                    ? null
                    : () {
                        Navigator.of(context).push<void>(
                          businessPageRoute<void>(
                            (_) => Scaffold(
                              backgroundColor: SubberryColors.canvas,
                              appBar: AppBar(
                                title: const Text('Membership Customers'),
                              ),
                              body: BusinessCustomersScreen(
                                repository: widget.repository,
                                businessId: widget.businessId,
                                membershipTier: tier.name,
                              ),
                            ),
                          ),
                        );
                      },
                icon: const Icon(Icons.people_alt_outlined),
                label: const Text('View Customers'),
              ),
              const SizedBox(height: 24),
              _MembershipDisclosure(
                title: 'Automatic Upgrade Rules',
                buildContent: (_) => Column(
                  children: [
                    const ListTile(
                      title: Text(
                        'Tiers update automatically based on verified purchases. Refunded purchases are excluded.',
                      ),
                    ),
                    ListTile(
                      title: Text(
                        nextTier == null
                            ? '${tier.name} is the highest tier'
                            : 'Next tier: ${nextTier.name}',
                      ),
                      subtitle: Text(
                        nextTier == null
                            ? 'This tier starts at ${tier.min} verified purchases.'
                            : 'Upgrades at ${nextTier.min} verified purchases.',
                      ),
                      trailing: Text('${nextTier?.discount ?? tier.discount}%'),
                    ),
                  ],
                ),
              ),
              _MembershipDisclosure(
                title: 'Customer Purchase Tracking',
                buildContent: (_) => _purchaseTracking(snapshot, members),
              ),
            ],
          ),
        );
      },
    );
  }
}

class _MembershipDisclosure extends StatefulWidget {
  const _MembershipDisclosure({
    super.key,
    required this.title,
    required this.buildContent,
    this.leading,
    this.subtitle,
    this.badge,
    this.maintainState = true,
  });

  final String title;
  final WidgetBuilder buildContent;
  final Widget? leading;
  final Widget? subtitle;
  final Widget? badge;
  final bool maintainState;

  @override
  State<_MembershipDisclosure> createState() => _MembershipDisclosureState();
}

class _MembershipDisclosureState extends State<_MembershipDisclosure> {
  bool _opened = false;
  bool _expanded = false;

  @override
  Widget build(BuildContext context) => Card(
    margin: const EdgeInsets.only(bottom: 10),
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      title: Text(widget.title),
      leading: widget.leading,
      subtitle: widget.subtitle,
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (widget.badge != null) ...[
            widget.badge!,
            const SizedBox(width: 6),
          ],
          Icon(_expanded ? Icons.keyboard_arrow_up : Icons.keyboard_arrow_down),
        ],
      ),
      maintainState: widget.maintainState,
      onExpansionChanged: (expanded) => setState(() {
        _expanded = expanded;
        _opened = _opened || expanded;
      }),
      children: [if (_opened) Builder(builder: widget.buildContent)],
    ),
  );
}

class _SubscriptionCard extends StatelessWidget {
  const _SubscriptionCard({required this.subscription, required this.onTap});

  final BusinessSubscription subscription;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(18),
        child: Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(18),
            border: Border.all(color: SubberryColors.line),
          ),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Expanded(
                    child: Text(
                      subscription.customer,
                      style: Theme.of(context).textTheme.titleMedium,
                    ),
                  ),
                  BusinessStatusBadge(label: subscription.status.label),
                ],
              ),
              const SizedBox(height: 3),
              Text(
                '${subscription.id} · ${subscription.business}',
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 10,
                ),
              ),
              const Divider(height: 20),
              Row(
                children: [
                  Expanded(child: _CardDatum('Plan', subscription.plan)),
                  Expanded(
                    child: _CardDatum(
                      'Price',
                      formatBusinessCurrency(subscription.price),
                    ),
                  ),
                  Expanded(
                    child: _CardDatum('Billing', subscription.billingPeriod),
                  ),
                ],
              ),
              const SizedBox(height: 11),
              Row(
                children: [
                  Expanded(
                    child: _CardDatum(
                      'Start date',
                      formatBusinessDate(subscription.startDate),
                    ),
                  ),
                  Expanded(
                    child: _CardDatum(
                      'Renewal date',
                      formatBusinessDate(subscription.renewalDate),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 10),
              const Align(
                alignment: Alignment.centerRight,
                child: Text(
                  'View membership details  ›',
                  style: TextStyle(
                    color: SubberryColors.action,
                    fontSize: 10,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _CardDatum extends StatelessWidget {
  const _CardDatum(this.label, this.value);

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Text(
        label,
        style: const TextStyle(color: SubberryColors.muted, fontSize: 9),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        maxLines: 1,
        overflow: TextOverflow.ellipsis,
        style: const TextStyle(
          color: SubberryColors.ink,
          fontSize: 11,
          fontWeight: FontWeight.w600,
        ),
      ),
    ],
  );
}

class _DetailRow extends StatelessWidget {
  const _DetailRow({required this.label, required this.value});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 6),
    child: Row(
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
          ),
        ),
        Text(
          value,
          style: const TextStyle(
            color: SubberryColors.ink,
            fontSize: 12,
            fontWeight: FontWeight.w600,
          ),
        ),
      ],
    ),
  );
}

String _rupees(int paise) => paise % 100 == 0
    ? (paise ~/ 100).toString()
    : (paise / 100).toStringAsFixed(2);

String _percent(num value) => value % 1 == 0
    ? value.toInt().toString()
    : value
          .toStringAsFixed(2)
          .replaceFirst(RegExp(r'0+$'), '')
          .replaceFirst(RegExp(r'\.$'), '');

int? _parsePaise(String? input) {
  final value = input?.trim() ?? '';
  if (!RegExp(r'^\d{1,12}(?:\.\d{1,2})?$').hasMatch(value)) return null;
  final parts = value.split('.');
  return int.parse(parts.first) * 100 +
      (parts.length == 2 ? int.parse(parts.last.padRight(2, '0')) : 0);
}

List<String> _purchaseDetails(BusinessMembershipPlan plan) {
  if (plan.discountTerms case final terms?) {
    return [
      'Annual fee: ${_rupees(terms.basePricePaise)} · ${_durationLabel(terms.validity)}',
      'Starting discount ${_percent(terms.startingDiscountPercent)}% · maximum ${_percent(terms.maximumDiscountPercent)}%',
      'Minimum order: ${_rupees(terms.minimumBillPaise)}',
      '+${_percent(terms.discountIncreasePercent)}% every ${terms.qualifyingPurchasesPerIncrease} qualifying purchase${terms.qualifyingPurchasesPerIncrease == 1 ? '' : 's'}',
      '-${_percent(terms.discountDecreasePercent)}% after ${terms.inactivityPeriodDays} inactive days',
    ];
  }
  if (plan.levelUpTerms case final terms?) {
    return [
      'Base price ₹${_rupees(terms.basePricePaise)}',
      'Validity ${_durationLabel(terms.validity)}',
      '${terms.minimumPurchases} minimum purchases to level up',
      'Up to ${_durationLabel(terms.levelUpPeriod)} to level up',
      'Minimum bill ₹${_rupees(terms.minimumBillPaise)}',
      if (terms.expiryRule case final rule?) 'Expiry: ${rule.label}',
      if (terms.failureRule case final rule?) 'Level-up failure: ${rule.label}',
    ];
  }
  final requirements = plan.purchaseRequirements;
  if (requirements == null) {
    return [
      '${formatBusinessCurrency(plan.price)} · ${plan.billingPeriod} · ${plan.duration}',
    ];
  }
  final discount = requirements.discountPercent;
  final percentage = discount % 1 == 0 ? discount.toInt() : discount;
  return [
    '$percentage% discount · '
        '${requirements.minimumPurchases}–${requirements.maximumPurchases} purchases',
  ];
}

Future<void> showMembershipPlanPreview(
  BuildContext context,
  BusinessMembershipPlan plan,
) {
  final terms = plan.discountTerms;
  return showModalBottomSheet<void>(
    context: context,
    isScrollControlled: true,
    showDragHandle: true,
    backgroundColor: SubberryColors.paper,
    builder: (sheetContext) => SafeArea(
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.sizeOf(sheetContext).height * .9,
        ),
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 4, 20, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Row(
                children: [
                  Container(
                    width: 44,
                    height: 44,
                    decoration: const BoxDecoration(
                      color: SubberryColors.selection,
                      borderRadius: BorderRadius.all(
                        Radius.circular(SubberryStyles.controlRadius),
                      ),
                    ),
                    child: const Icon(Icons.visibility_outlined),
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Membership preview',
                          style: Theme.of(sheetContext).textTheme.titleLarge,
                        ),
                        const Text(
                          'This is how members will see the benefits.',
                          style: TextStyle(
                            color: SubberryColors.muted,
                            fontSize: 12,
                          ),
                        ),
                      ],
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close preview',
                    onPressed: () => Navigator.pop(sheetContext),
                    icon: const Icon(Icons.close_rounded),
                  ),
                ],
              ),
              const SizedBox(height: 18),
              if (terms == null) ...[
                Text(
                  plan.name,
                  style: Theme.of(sheetContext).textTheme.titleLarge,
                ),
                const SizedBox(height: 14),
                for (final detail in _purchaseDetails(plan))
                  Padding(
                    padding: const EdgeInsets.only(bottom: 12),
                    child: Text(detail),
                  ),
              ] else ...[
                _MembershipPreviewContent(plan: plan, terms: terms),
              ],
              if (plan.description.isNotEmpty) ...[
                const Divider(height: 28),
                Text(plan.description),
              ],
              const SizedBox(height: 20),
              FilledButton(
                onPressed: () => Navigator.pop(sheetContext),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    ),
  );
}

class _MembershipPreviewContent extends StatelessWidget {
  const _MembershipPreviewContent({required this.plan, required this.terms});

  final BusinessMembershipPlan plan;
  final MembershipDiscountTerms terms;

  @override
  Widget build(BuildContext context) {
    final duration = _durationLabel(terms.validity);
    final annualFee = '₹${_rupees(terms.basePricePaise)}';
    final minOrder = '₹${_rupees(terms.minimumBillPaise)}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Container(
          padding: const EdgeInsets.all(16),
          decoration: const BoxDecoration(
            color: SubberryColors.selection,
            borderRadius: BorderRadius.all(
              Radius.circular(SubberryStyles.cardRadius),
            ),
          ),
          child: Row(
            children: [
              const Icon(Icons.workspace_premium_rounded, size: 28),
              const SizedBox(width: 10),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      plan.name,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const Text(
                      'Annual Membership',
                      style: TextStyle(color: SubberryColors.muted),
                    ),
                  ],
                ),
              ),
              BusinessStatusBadge(
                label: plan.enabled ? 'Available' : 'Unavailable',
              ),
            ],
          ),
        ),
        const SizedBox(height: 14),
        Row(
          children: [
            Expanded(
              child: _AnnualPlanMetric(
                icon: Icons.sell_outlined,
                value: annualFee,
                label: 'Per year',
                color: SubberryColors.surface,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _AnnualPlanMetric(
                icon: Icons.percent_rounded,
                value:
                    '${_percent(terms.startingDiscountPercent)}% – ${_percent(terms.maximumDiscountPercent)}%',
                label: 'Discount range',
                color: SubberryColors.selection,
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: _AnnualPlanMetric(
                icon: Icons.calendar_month_outlined,
                value: duration,
                label: 'Validity',
                color: SubberryColors.surface,
              ),
            ),
          ],
        ),
        const SizedBox(height: 20),
        _AnnualPlanLine(
          icon: Icons.sell_outlined,
          text: 'Annual fee: $annualFee / $duration',
        ),
        _AnnualPlanLine(
          icon: Icons.shopping_cart_outlined,
          text: 'Minimum order: $minOrder',
        ),
        _AnnualPlanLine(
          icon: Icons.trending_up_rounded,
          text:
              '+${_percent(terms.discountIncreasePercent)}% every ${terms.qualifyingPurchasesPerIncrease} qualifying ${terms.qualifyingPurchasesPerIncrease == 1 ? 'purchase' : 'purchases'}',
          color: SubberryColors.success,
        ),
        _AnnualPlanLine(
          icon: Icons.trending_down_rounded,
          text:
              '–${_percent(terms.discountDecreasePercent)}% after ${terms.inactivityPeriodDays} inactive days',
          color: SubberryColors.error,
        ),
      ],
    );
  }
}

String _durationLabel(MembershipDuration duration) {
  final unit = duration.unit.name;
  return '${duration.value} ${duration.value == 1 ? unit.substring(0, unit.length - 1) : unit}';
}

class _CreateMembershipForm extends StatefulWidget {
  const _CreateMembershipForm({
    this.plan,
    required this.canPublish,
    required this.onSave,
  });

  final BusinessMembershipPlan? plan;
  final bool canPublish;
  final Future<void> Function(BusinessMembershipPlan) onSave;

  @override
  State<_CreateMembershipForm> createState() => _CreateMembershipFormState();
}

class _CreateMembershipFormState extends State<_CreateMembershipForm> {
  final _formKey = GlobalKey<FormState>();
  late final _previousTerms = widget.plan?.levelUpTerms;
  late final _discountTerms = widget.plan?.discountTerms;
  late final _minimumBill = TextEditingController(
    text: _discountTerms == null
        ? _previousTerms == null
              ? null
              : _rupees(_previousTerms.minimumBillPaise)
        : _rupees(_discountTerms.minimumBillPaise),
  );
  late final _startingDiscount = TextEditingController(
    text: _discountTerms?.startingDiscountPercent.toString() ?? '5',
  );
  late final _maximumDiscount = TextEditingController(
    text: _discountTerms?.maximumDiscountPercent.toString() ?? '20',
  );
  late final _discountIncrease = TextEditingController(
    text: _discountTerms?.discountIncreasePercent.toString() ?? '2',
  );
  late final _qualifyingPurchases = TextEditingController(
    text: _discountTerms?.qualifyingPurchasesPerIncrease.toString() ?? '1',
  );
  late final _inactivityPeriod = TextEditingController(
    text: _discountTerms?.inactivityPeriodDays.toString() ?? '30',
  );
  late final _discountDecrease = TextEditingController(
    text: _discountTerms?.discountDecreasePercent.toString() ?? '2',
  );
  late bool _available = widget.canPublish && (widget.plan?.enabled ?? true);
  bool _saving = false;
  String? _saveError;

  @override
  void dispose() {
    _minimumBill.dispose();
    _startingDiscount.dispose();
    _maximumDiscount.dispose();
    _discountIncrease.dispose();
    _qualifyingPurchases.dispose();
    _inactivityPeriod.dispose();
    _discountDecrease.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => PopScope(
    canPop: !_saving,
    child: Scaffold(
      backgroundColor: SubberryColors.canvas,
      appBar: AppBar(
        leading: IconButton(
          tooltip: 'Back',
          onPressed: _saving ? null : () => Navigator.pop(context),
          icon: const Icon(Icons.arrow_back_rounded),
        ),
        title: Text(
          widget.plan == null ? 'Create Membership' : 'Edit Membership',
          style: Theme.of(context).textTheme.titleLarge,
        ),
      ),
      body: SafeArea(
        top: false,
        bottom: false,
        child: Align(
          alignment: Alignment.topCenter,
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 700),
            child: _buildForm(),
          ),
        ),
      ),
      bottomNavigationBar: _formActions(),
    ),
  );

  /* Previous level-up form retained here temporarily while older membership
     records remain supported by the data model.
  Widget _legacyBuildForm() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(
      SubberryStyles.pageInset,
      10,
      SubberryStyles.pageInset,
      24,
    ),
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _formSection([
            _sectionTitle('Membership details', Icons.card_membership_outlined),
            const SizedBox(height: 14),
            _labelledField(
              'Membership name',
              TextFormField(
                key: const ValueKey('Membership Name'),
                controller: _name,
                enabled: !_saving,
                decoration: _fieldDecoration('Enter membership name'),
                maxLength: 120,
                textCapitalization: TextCapitalization.words,
                textInputAction: TextInputAction.next,
                validator: (value) => (value ?? '').trim().isEmpty
                    ? 'Enter a membership name.'
                    : null,
              ),
            ),
            const SizedBox(height: 14),
            if (_editingLegacy)
              _legacyPurchaseFields()
            else
              _fieldPair(
                _labelledField(
                  'Base price (₹)',
                  _termField(_basePrice, 'Base Price (₹)', money: true),
                ),
                _labelledField(
                  'Validity',
                  _durationInputs(
                    _validity,
                    'Validity duration',
                    'Validity unit',
                    _validityUnit,
                    (unit) => setState(() => _validityUnit = unit),
                    units: const [
                      MembershipDurationUnit.months,
                      MembershipDurationUnit.years,
                    ],
                  ),
                  help: _terms?.validity.unit == MembershipDurationUnit.days
                      ? 'Previously ${_durationLabel(_terms!.validity)}. Enter a duration in months or years.'
                      : null,
                ),
              ),
          ]),
          if (!_editingLegacy) ...[
            const SizedBox(height: 14),
            _formSection([
              _sectionTitle('Level-up requirements', Icons.trending_up_rounded),
              const SizedBox(height: 14),
              _fieldPair(
                _labelledField(
                  'Minimum purchases',
                  _termField(
                    _minimum,
                    'Minimum Purchases for Level-up',
                    hint: 'Number of purchases',
                  ),
                ),
                _labelledField(
                  'Minimum bill amount (₹)',
                  _termField(
                    _minimumBill,
                    'Minimum Bill Amount (₹)',
                    money: true,
                  ),
                ),
              ),
              const SizedBox(height: 14),
              _labelledField(
                'Time limit',
                _durationInputs(
                  _period,
                  'Level-up duration',
                  'Level-up period unit',
                  _periodUnit,
                  (unit) => setState(() => _periodUnit = unit),
                ),
                help: 'The purchase target must be met within this time.',
              ),
              const SizedBox(height: 14),
              DecoratedBox(
                decoration: BoxDecoration(
                  color: SubberryColors.selection,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Padding(
                  padding: const EdgeInsets.all(12),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.undo_rounded,
                        size: 20,
                        color: SubberryColors.action,
                      ),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              LevelUpFailureRule.returnToPreviousLevel.label,
                              style: Theme.of(context).textTheme.labelLarge,
                            ),
                            Text(
                              'Applies if the purchase target is missed.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                          ],
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ]),
          ],
          const SizedBox(height: 14),
          _formSection([
            _labelledField(
              'Description (optional)',
              TextFormField(
                key: const ValueKey('Description (optional)'),
                controller: _description,
                enabled: !_saving,
                minLines: 2,
                maxLines: 4,
                maxLength: 1000,
                textCapitalization: TextCapitalization.sentences,
                decoration: _fieldDecoration('Add a short description'),
              ),
            ),
            const SizedBox(height: 12),
            const Divider(height: 1),
            SwitchListTile.adaptive(
              contentPadding: EdgeInsets.zero,
              title: const Text('Membership Availability'),
              value: _available,
              onChanged: _saving
                  ? null
                  : (value) => setState(() => _available = value),
            ),
          ]),
        ],
      ),
    ),
  );

  */

  Widget _buildForm() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(
      SubberryStyles.pageInset,
      10,
      SubberryStyles.pageInset,
      24,
    ),
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Set up a ₹${_rupees(purchaseMembershipPricePaise)} annual membership with progressive discounts.',
            textAlign: TextAlign.center,
            style: Theme.of(context).textTheme.bodyMedium,
          ),
          const SizedBox(height: 18),
          _formSection([
            _sectionTitle('Discount settings', Icons.percent_rounded),
            const SizedBox(height: 14),
            _labelledField(
              'Minimum purchase amount',
              _termField(_minimumBill, 'Minimum Purchase Amount', money: true),
              help: 'Orders must meet this amount to qualify for a discount.',
            ),
            const SizedBox(height: 14),
            _fieldPair(
              _labelledField(
                'Starting discount',
                _percentageField(_startingDiscount, 'Starting Discount'),
              ),
              _labelledField(
                'Maximum discount',
                _percentageField(_maximumDiscount, 'Maximum Discount'),
              ),
            ),
          ]),
          const SizedBox(height: 14),
          _formSection([
            _sectionTitle('Reward progression', Icons.bar_chart_rounded),
            const SizedBox(height: 14),
            _labelledField(
              'Discount increase per purchase',
              _percentageField(
                _discountIncrease,
                'Discount Increase Per Purchase',
              ),
            ),
            const SizedBox(height: 14),
            _labelledField(
              'Qualifying purchases per increase',
              _termField(
                _qualifyingPurchases,
                'Qualifying Purchases Per Increase',
                hint: 'Number of purchases',
              ),
              help: 'The discount rises after every qualifying purchase.',
            ),
          ]),
          const SizedBox(height: 14),
          _formSection([
            _sectionTitle('Inactivity rule', Icons.schedule_outlined),
            const SizedBox(height: 14),
            _labelledField('Inactivity period', _daysField(_inactivityPeriod)),
            const SizedBox(height: 14),
            _labelledField(
              'Discount decrease',
              _percentageField(_discountDecrease, 'Discount Decrease'),
              help: 'The discount will not fall below the starting discount.',
            ),
          ]),
          const SizedBox(height: 14),
          _formSection([_availabilityControl()]),
        ],
      ),
    ),
  );

  Widget _formActions() => DecoratedBox(
    decoration: SubberryStyles.bottomBar,
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(20, 10, 20, 12),
      child: Center(
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 660),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              if (_saveError case final error?)
                Semantics(
                  liveRegion: true,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: Text(error, textAlign: TextAlign.center),
                  ),
                ),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: _saving ? null : _preview,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: const Text('Preview'),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    flex: 2,
                    child: FilledButton(
                      onPressed: _saving ? null : _save,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size(0, 48),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: Text(
                        _saving
                            ? 'Saving…'
                            : widget.plan == null
                            ? 'Create Membership'
                            : 'Save Membership',
                        textAlign: TextAlign.center,
                      ),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
      ),
    ),
  );

  /*
  Widget _legacyPurchaseFields() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      TextFormField(
        controller: _discount,
        enabled: !_saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        decoration: businessInputDecoration('Discount Percentage'),
        validator: (value) {
          final discount = num.tryParse((value ?? '').trim());
          return discount != null &&
                  discount.isFinite &&
                  discount >= 0 &&
                  discount <= 100
              ? null
              : 'Enter a percentage from 0 to 100.';
        },
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _minimum,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        decoration: businessInputDecoration('Minimum Purchases'),
        validator: (value) => (int.tryParse((value ?? '').trim()) ?? -1) < 0
            ? 'Enter a whole number of 0 or more.'
            : null,
      ),
      const SizedBox(height: 10),
      TextFormField(
        controller: _maximum,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        decoration: businessInputDecoration('Maximum Purchases'),
        validator: (value) {
          final maximum = int.tryParse((value ?? '').trim());
          if (maximum == null || maximum < 0) {
            return 'Enter a whole number of 0 or more.';
          }
          final minimum = int.tryParse(_minimum.text.trim());
          return minimum != null && maximum < minimum
              ? 'Enter a value at least equal to the minimum.'
              : null;
        },
      ),
    ],
  );

  */

  Widget _formSection(List<Widget> children) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _sectionTitle(String label, IconData icon) => Semantics(
    header: true,
    child: Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: const BoxDecoration(
            color: SubberryColors.selection,
            borderRadius: BorderRadius.all(Radius.circular(11)),
          ),
          child: Icon(icon, size: 19, color: SubberryColors.action),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
      ],
    ),
  );

  Widget _labelledField(String label, Widget field, {String? help}) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 6),
      Semantics(label: label, child: field),
      if (help != null) ...[
        const SizedBox(height: 4),
        Text(help, style: Theme.of(context).textTheme.bodySmall),
      ],
    ],
  );

  Widget _fieldPair(Widget first, Widget second) => LayoutBuilder(
    builder: (context, constraints) {
      final scale = MediaQuery.textScalerOf(context).scale(14) / 14;
      if (constraints.maxWidth >= 500 * scale) {
        return Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: first),
            const SizedBox(width: 14),
            Expanded(child: second),
          ],
        );
      }
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [first, const SizedBox(height: 14), second],
      );
    },
  );

  InputDecoration _fieldDecoration(String? hint) => InputDecoration(
    hintText: hint,
    counterText: '',
    filled: true,
    fillColor: SubberryColors.canvas,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 14),
    errorMaxLines: 2,
  );

  Widget _availabilityControl() => MergeSemantics(
    child: Row(
      children: [
        Expanded(
          child: Text(
            'Membership Availability',
            style: Theme.of(context).textTheme.titleMedium,
          ),
        ),
        Stack(
          children: [
            Switch(
              value: _available,
              onChanged: _saving || !widget.canPublish
                  ? null
                  : (value) => setState(() => _available = value),
            ),
            if (_available && !_saving)
              const PositionedDirectional(
                start: 13,
                top: 0,
                bottom: 0,
                child: IgnorePointer(
                  child: Center(
                    child: Icon(
                      Icons.check_rounded,
                      color: SubberryColors.paper,
                      size: 17,
                    ),
                  ),
                ),
              ),
          ],
        ),
      ],
    ),
  );

  Widget _termField(
    TextEditingController controller,
    String key, {
    bool money = false,
    String? hint,
  }) => TextFormField(
    key: ValueKey(key),
    controller: controller,
    enabled: !_saving,
    keyboardType: TextInputType.numberWithOptions(decimal: money),
    textInputAction: TextInputAction.next,
    decoration: _fieldDecoration(hint ?? (money ? 'Enter amount' : null)),
    validator: (value) {
      if (money) {
        final amount = _parsePaise(value);
        if (amount == null) {
          return 'Enter an amount with up to two decimal places.';
        }
        return amount > 0 ? null : 'Enter an amount greater than zero.';
      }
      final input = value?.trim() ?? '';
      final number = int.tryParse(input);
      return !RegExp(r'^\d{1,9}$').hasMatch(input) ||
              number == null ||
              number < 1
          ? 'Enter a positive whole number.'
          : null;
    },
  );

  Widget _percentageField(TextEditingController controller, String key) =>
      TextFormField(
        key: ValueKey(key),
        controller: controller,
        enabled: !_saving,
        keyboardType: const TextInputType.numberWithOptions(decimal: true),
        textInputAction: TextInputAction.next,
        decoration: _fieldDecoration('Enter percentage')
            .copyWith(suffixText: '%'),
        validator: (value) {
          final percentage = num.tryParse(value?.trim() ?? '');
          if (percentage == null ||
              !percentage.isFinite ||
              percentage <= 0 ||
              percentage > 100) {
            return 'Enter a percentage from 1 to 100.';
          }
          if (identical(controller, _maximumDiscount)) {
            final starting = num.tryParse(_startingDiscount.text.trim());
            if (starting != null && percentage < starting) {
              return 'Must be at least the starting discount.';
            }
          }
          return null;
        },
      );

  Widget _daysField(TextEditingController controller) => TextFormField(
    key: const ValueKey('Inactivity Period'),
    controller: controller,
    enabled: !_saving,
    keyboardType: TextInputType.number,
    textInputAction: TextInputAction.next,
    decoration: _fieldDecoration('Number of days').copyWith(suffixText: 'days'),
    validator: (value) {
      final days = int.tryParse(value?.trim() ?? '');
      return days == null || days < 1 ? 'Enter at least 1 day.' : null;
    },
  );

  /*
  Widget _durationInputs(
    TextEditingController controller,
    String valueLabel,
    String unitLabel,
    MembershipDurationUnit unit,
    ValueChanged<MembershipDurationUnit> onChanged, {
    List<MembershipDurationUnit> units = MembershipDurationUnit.values,
  }) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(
        child: Semantics(
          label: valueLabel,
          child: _termField(controller, valueLabel, hint: 'Duration'),
        ),
      ),
      const SizedBox(width: 8),
      Expanded(
        child: Semantics(
          label: unitLabel,
          child: DropdownButtonFormField<MembershipDurationUnit>(
            key: ValueKey(unitLabel),
            initialValue: unit,
            isExpanded: true,
            decoration: _fieldDecoration(null),
            items: [
              for (final option in units)
                DropdownMenuItem(
                  value: option,
                  child: Text(
                    '${option.name[0].toUpperCase()}${option.name.substring(1)}',
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
            ],
            onChanged: _saving
                ? null
                : (value) {
                    if (value != null) onChanged(value);
                  },
          ),
        ),
      ),
    ],
  );

  */

  bool _validateForm() {
    FocusScope.of(context).unfocus();
    final invalidFields = _formKey.currentState!.validateGranularly();
    if (invalidFields.isEmpty) return true;

    final firstInvalid = invalidFields.first;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || !firstInvalid.mounted) return;
      unawaited(
        Scrollable.ensureVisible(
          firstInvalid.context,
          alignment: .15,
          duration: const Duration(milliseconds: 220),
        ),
      );
    });
    return false;
  }

  BusinessMembershipPlan _membership() {
    return BusinessMembershipPlan.purchaseMembership(
      name: widget.plan?.name ?? 'Membership',
      enabled: widget.canPublish && _available,
      description: widget.plan?.description ?? '',
      branches: widget.plan?.branches ?? const ['Hyderabad'],
      discountTerms: (
        basePricePaise: purchaseMembershipPricePaise,
        validity: (value: 1, unit: MembershipDurationUnit.years),
        minimumBillPaise: _parsePaise(_minimumBill.text)!,
        startingDiscountPercent: num.parse(_startingDiscount.text.trim()),
        maximumDiscountPercent: num.parse(_maximumDiscount.text.trim()),
        discountIncreasePercent: num.parse(_discountIncrease.text.trim()),
        qualifyingPurchasesPerIncrease: int.parse(
          _qualifyingPurchases.text.trim(),
        ),
        inactivityPeriodDays: int.parse(_inactivityPeriod.text.trim()),
        discountDecreasePercent: num.parse(_discountDecrease.text.trim()),
      ),
    );
  }

  Future<void> _save() async {
    if (_saving || !_validateForm()) return;
    final membership = _membership();
    FocusScope.of(context).unfocus();
    setState(() {
      _saving = true;
      _saveError = null;
    });
    try {
      await widget.onSave(membership).timeout(const Duration(seconds: 15));
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = error is AccountException
            ? error.message
            : 'Could not save this membership. Please try again.';
      });
    }
  }

  Future<void> _preview() async {
    if (_saving || !_validateForm()) return;
    final membership = _membership();
    final terms = membership.discountTerms!;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (sheetContext) => SafeArea(
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: MediaQuery.sizeOf(sheetContext).height * .9,
          ),
          child: SingleChildScrollView(
            padding: const EdgeInsets.fromLTRB(20, 4, 20, 20),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Container(
                      width: 44,
                      height: 44,
                      decoration: const BoxDecoration(
                        color: SubberryColors.selection,
                        borderRadius: BorderRadius.all(Radius.circular(14)),
                      ),
                      child: const Icon(Icons.visibility_outlined),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            'Membership preview',
                            style: Theme.of(sheetContext).textTheme.titleLarge,
                          ),
                          Text(
                            'This is how customers will see the benefits.',
                            style: Theme.of(sheetContext).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    IconButton(
                      tooltip: 'Close preview',
                      onPressed: () => Navigator.pop(sheetContext),
                      icon: const Icon(Icons.close_rounded),
                    ),
                  ],
                ),
                const SizedBox(height: 18),
                _previewHero(terms),
                const SizedBox(height: 16),
                _previewDetail(
                  Icons.percent_rounded,
                  'Starting discount',
                  '${_percent(terms.startingDiscountPercent)}%',
                ),
                _previewDetail(
                  Icons.trending_up_rounded,
                  'Increases by',
                  '${_percent(terms.discountIncreasePercent)}% per ${terms.qualifyingPurchasesPerIncrease == 1 ? 'qualifying purchase' : '${terms.qualifyingPurchasesPerIncrease} qualifying purchases'}',
                ),
                _previewDetail(
                  Icons.track_changes_outlined,
                  'Maximum discount',
                  '${_percent(terms.maximumDiscountPercent)}%',
                ),
                _previewDetail(
                  Icons.schedule_outlined,
                  'Decreases by',
                  '${_percent(terms.discountDecreasePercent)}% after ${terms.inactivityPeriodDays} days of inactivity',
                ),
                const SizedBox(height: 18),
                _howItWorks(terms),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: () => Navigator.pop(sheetContext),
                  child: const Text('Close'),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewHero(MembershipDiscountTerms terms) => DecoratedBox(
    decoration: const BoxDecoration(
      color: SubberryColors.selection,
      borderRadius: BorderRadius.all(
        Radius.circular(SubberryStyles.cardRadius),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(18),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              const Icon(Icons.workspace_premium_outlined, size: 26),
              const SizedBox(width: 10),
              Text('Membership', style: Theme.of(context).textTheme.titleLarge),
            ],
          ),
          const SizedBox(height: 14),
          Text(
            '₹${_rupees(terms.basePricePaise)} / year',
            style: Theme.of(context).textTheme.headlineSmall,
          ),
          const SizedBox(height: 14),
          Row(
            children: [
              Expanded(
                child: _previewPill(
                  Icons.calendar_month_outlined,
                  'Valid for 1 year',
                ),
              ),
              const SizedBox(width: 10),
              Expanded(
                child: _previewPill(
                  Icons.sell_outlined,
                  'Orders above ₹${_rupees(terms.minimumBillPaise)}',
                ),
              ),
            ],
          ),
        ],
      ),
    ),
  );

  Widget _previewPill(IconData icon, String label) => Container(
    padding: const EdgeInsets.all(10),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(12),
      border: Border.all(color: SubberryColors.selectionBorder),
    ),
    child: Row(
      children: [
        Icon(icon, size: 18),
        const SizedBox(width: 7),
        Expanded(
          child: Text(label, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
  );

  Widget _previewDetail(IconData icon, String label, String value) => Padding(
    padding: const EdgeInsets.only(bottom: 12),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 22),
        const SizedBox(width: 12),
        Expanded(child: Text(label)),
        const SizedBox(width: 12),
        Flexible(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      ],
    ),
  );

  Widget _howItWorks(MembershipDiscountTerms terms) => DecoratedBox(
    decoration: const BoxDecoration(
      color: SubberryColors.surface,
      borderRadius: BorderRadius.all(
        Radius.circular(SubberryStyles.cardRadius),
      ),
    ),
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text('How it works', style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 10),
          _howItWorksLine(
            'Pay ₹${_rupees(terms.basePricePaise)} for one year.',
          ),
          _howItWorksLine(
            'Get ${_percent(terms.startingDiscountPercent)}% off eligible orders above ₹${_rupees(terms.minimumBillPaise)}.',
          ),
          _howItWorksLine(
            'Your discount increases by ${_percent(terms.discountIncreasePercent)}% after every ${terms.qualifyingPurchasesPerIncrease} qualifying purchase${terms.qualifyingPurchasesPerIncrease == 1 ? '' : 's'}.',
          ),
          _howItWorksLine(
            'It can rise up to ${_percent(terms.maximumDiscountPercent)}%.',
          ),
          _howItWorksLine(
            'After ${terms.inactivityPeriodDays} inactive days, it reduces by ${_percent(terms.discountDecreasePercent)}%, but never below the starting discount.',
          ),
        ],
      ),
    ),
  );

  Widget _howItWorksLine(String text) => Padding(
    padding: const EdgeInsets.only(bottom: 8),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Icon(Icons.check_circle_rounded, size: 18),
        const SizedBox(width: 9),
        Expanded(
          child: Text(text, style: Theme.of(context).textTheme.bodySmall),
        ),
      ],
    ),
  );
}

class _MembershipPlanForm extends StatefulWidget {
  const _MembershipPlanForm({this.plan, required this.canPublish});

  final BusinessMembershipPlan? plan;
  final bool canPublish;

  @override
  State<_MembershipPlanForm> createState() => _MembershipPlanFormState();
}

class _MembershipPlanFormState extends State<_MembershipPlanForm> {
  final _formKey = GlobalKey<FormState>();
  late final _nameController = TextEditingController(
    text: widget.plan?.name ?? '',
  );
  late final _priceController = TextEditingController(
    text: widget.plan?.price.toString() ?? '299',
  );
  late final _descriptionController = TextEditingController(
    text: widget.plan?.description ?? '',
  );
  late final _benefitsController = TextEditingController(
    text: widget.plan?.benefits.join('\n') ?? '',
  );
  late String _billingPeriod = widget.plan?.billingPeriod ?? 'Monthly';
  late bool _enabled = widget.canPublish && (widget.plan?.enabled ?? true);

  @override
  void dispose() {
    _nameController.dispose();
    _priceController.dispose();
    _descriptionController.dispose();
    _benefitsController.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return SafeArea(
      child: Padding(
        padding: EdgeInsets.fromLTRB(20, 0, 20, bottom + 20),
        child: SingleChildScrollView(
          child: Form(
            key: _formKey,
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              mainAxisSize: MainAxisSize.min,
              children: [
                Text(
                  widget.plan == null ? 'Add membership plan' : 'Edit plan',
                  style: Theme.of(context).textTheme.titleLarge,
                ),
                const SizedBox(height: 15),
                TextFormField(
                  controller: _nameController,
                  decoration: businessInputDecoration('Plan name'),
                  validator: (value) => value == null || value.trim().isEmpty
                      ? 'Enter a plan name.'
                      : null,
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _priceController,
                  keyboardType: TextInputType.number,
                  decoration: businessInputDecoration(
                    'Price',
                    prefixIcon: const Icon(Icons.currency_rupee_rounded),
                  ),
                  validator: (value) {
                    final price = int.tryParse(value ?? '');
                    return price == null || price <= 0
                        ? 'Enter a valid price.'
                        : null;
                  },
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _descriptionController,
                  maxLines: 3,
                  decoration: businessInputDecoration('Plan description'),
                ),
                const SizedBox(height: 10),
                TextFormField(
                  controller: _benefitsController,
                  maxLines: 3,
                  decoration: businessInputDecoration(
                    'Benefits',
                    hint: 'One benefit per line',
                  ),
                ),
                const SizedBox(height: 10),
                DropdownButtonFormField<String>(
                  initialValue: _billingPeriod,
                  decoration: businessInputDecoration('Billing period'),
                  items: const [
                    DropdownMenuItem(value: 'Monthly', child: Text('Monthly')),
                    DropdownMenuItem(
                      value: 'Quarterly',
                      child: Text('Quarterly'),
                    ),
                    DropdownMenuItem(value: 'Yearly', child: Text('Yearly')),
                  ],
                  onChanged: (value) =>
                      setState(() => _billingPeriod = value ?? 'Monthly'),
                ),
                const SizedBox(height: 10),
                const ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('Branch'),
                  subtitle: Text('Hyderabad'),
                  leading: Icon(Icons.location_on_outlined),
                ),
                SwitchListTile.adaptive(
                  contentPadding: EdgeInsets.zero,
                  title: const Text('Plan available'),
                  value: _enabled,
                  onChanged: widget.canPublish
                      ? (value) => setState(() => _enabled = value)
                      : null,
                ),
                const SizedBox(height: 8),
                SizedBox(
                  width: double.infinity,
                  child: OutlinedButton(
                    onPressed: _preview,
                    child: const Text('Preview plan'),
                  ),
                ),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton(
                    onPressed: _save,
                    child: const Text('Save plan'),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  void _save() {
    if (!_formKey.currentState!.validate()) return;
    final duration = switch (_billingPeriod) {
      'Quarterly' => '3 months',
      'Yearly' => '12 months',
      _ => '1 month',
    };
    Navigator.pop(
      context,
      BusinessMembershipPlan(
        id: widget.plan?.id ?? '',
        name: _nameController.text.trim(),
        price: int.parse(_priceController.text.trim()),
        billingPeriod: _billingPeriod,
        duration: duration,
        enabled: _enabled,
        description: _descriptionController.text.trim(),
        benefits: _benefitsController.text
            .split('\n')
            .map((benefit) => benefit.trim())
            .where((benefit) => benefit.isNotEmpty)
            .toList(growable: false),
        branches: const ['Hyderabad'],
      ),
    );
  }

  Future<void> _preview() => showDialog<void>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(
        _nameController.text.trim().isEmpty
            ? 'Membership plan preview'
            : _nameController.text.trim(),
      ),
      content: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              '${_priceController.text.trim().isEmpty ? '—' : formatBusinessCurrency(int.tryParse(_priceController.text.trim()) ?? 0)} · $_billingPeriod',
            ),
            const SizedBox(height: 8),
            Text(_descriptionController.text.trim()),
            const SizedBox(height: 8),
            const Text('Hyderabad'),
            for (final benefit
                in _benefitsController.text
                    .split('\n')
                    .map((item) => item.trim())
                    .where((item) => item.isNotEmpty))
              Padding(
                padding: const EdgeInsets.only(top: 5),
                child: Text('• $benefit'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Close preview'),
        ),
      ],
    ),
  );
}

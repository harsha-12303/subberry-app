import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter/semantics.dart';

import '../../loading_ui.dart';
import '../../core/membership_rewards.dart';
import '../../membership_reward_presentation.dart';
import '../../accounts.dart';
import '../design/subberry_theme.dart';
import '../models/business_management.dart';
import '../services/business_reporting_clock.dart';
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
    this.initialBusiness,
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
  final Map<String, dynamic>? initialBusiness;
  final FirestoreRepository repository;

  @override
  State<BusinessSubscriptionsScreen> createState() =>
      _BusinessSubscriptionsScreenState();
}

class _BusinessSubscriptionsScreenState
    extends State<BusinessSubscriptionsScreen> {
  final _searchController = TextEditingController();
  StreamSubscription<List<FirestoreDocument>>? _subscriptionsListener;
  StreamSubscription<List<FirestoreDocument>>? _membershipBillsListener;
  StreamSubscription<List<FirestoreDocument>>? _plansListener;
  StreamSubscription<FirestoreDocument?>? _businessListener;
  Map<String, dynamic> _business = const {};
  List<BusinessSubscription> _subscriptions = const [];
  List<FirestoreDocument>? _membershipRecords;
  List<FirestoreDocument>? _membershipBills;
  List<FirestoreDocument>? _planRecords;
  late final _reportingClock = BusinessReportingClock(() {
    if (mounted) setState(() {});
  });
  bool _membershipBillsLoading = true;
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
    unawaited(_membershipBillsListener?.cancel());
    unawaited(_plansListener?.cancel());
    unawaited(_businessListener?.cancel());
    _reportingClock.dispose();
    _searchController.dispose();
    super.dispose();
  }

  void _loadBusinessData() {
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_membershipBillsListener?.cancel());
    _membershipBillsListener = null;
    unawaited(_plansListener?.cancel());
    unawaited(_businessListener?.cancel());
    final businessId = widget.businessId;
    setState(() {
      _subscriptions = const [];
      _membershipRecords = null;
      _membershipBills = null;
      _planRecords = null;
      _membershipBillsLoading = true;
      _plans = const [];
      _business = widget.initialBusiness ?? const {};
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

    _businessListener = _repository.watchBusinessRecord(businessId).listen((
      record,
    ) {
      if (mounted && record != null) setState(() => _business = record.data);
    }, onError: (Object _) {});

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
              _membershipRecords = records;
              final trusted = BusinessRecords.totalsSource(records);
              if (trusted == null) return;
              _memberCount = {
                for (final record in trusted)
                  record.data['customerId']?.toString() ?? record.id,
              }.length;
              _subscriptions = trusted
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
            if (BusinessRecords.totalsSource(records) != null) {
              receivedFirstValue('subscriptions');
            }
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _membershipRecords = null;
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
              _planRecords = records;
              final trusted = BusinessRecords.totalsSource(records);
              if (trusted == null) return;
              _plans = trusted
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
            if (BusinessRecords.totalsSource(records) == null) return;
            if (widget.plansOnly && _membershipBillsListener == null) {
              _membershipBillsListener = _repository
                  .watchBusinessTransactions(businessId)
                  .listen(
                    (records) {
                      if (mounted && widget.businessId == businessId) {
                        setState(() {
                          _membershipBills = records;
                          _membershipBillsLoading =
                              BusinessRecords.totalsSource(records) == null;
                        });
                      }
                    },
                    onError: (Object _) {
                      if (mounted && widget.businessId == businessId) {
                        setState(() {
                          _membershipBills = null;
                          _membershipBillsLoading = false;
                        });
                      }
                    },
                  );
            }
            receivedFirstValue('plans');
          },
          onError: (Object error) {
            if (!mounted) return;
            setState(() {
              _loading = false;
              _plansLoading = false;
              _planRecords = null;
              _plansError = 'Membership plans could not be loaded.';
              _loadError = _plansError;
            });
          },
        );
  }

  List<BusinessSubscription> get _filteredSubscriptions {
    final query = _searchController.text.trim().toLowerCase();
    final now = DateTime.now();
    final filtered = _subscriptions.where((subscription) {
      final matchesQuery =
          query.isEmpty ||
          subscription.id.toLowerCase().contains(query) ||
          subscription.customer.toLowerCase().contains(query) ||
          subscription.business.toLowerCase().contains(query);
      final matchesStatus =
          _statusFilter == 'All' ||
          subscription.statusAt(now).label == _statusFilter;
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
    _reportingClock.schedule(
      DateTime.now(),
      _subscriptions.map((item) => item.renewalDate),
    );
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
    final now = DateTime.now();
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
                '${_subscriptions.where((item) => item.statusAt(now) == SubscriptionStatus.active).length}',
                Icons.card_membership_rounded,
              ),
              BusinessMetric(
                'Cancelled',
                '${_subscriptions.where((item) => item.statusAt(now) == SubscriptionStatus.cancelled).length}',
                Icons.event_busy_rounded,
              ),
              BusinessMetric(
                'Expired',
                '${_subscriptions.where((item) => item.statusAt(now) == SubscriptionStatus.expired).length}',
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

  Widget _buildPlansPage(BuildContext context) {
    final hasRewardPlan = _plans.any((plan) => plan.rewards != null);
    final memberships = BusinessRecords.totalsSource(_membershipRecords);
    final bills = BusinessRecords.totalsSource(_membershipBills);
    final planLinks = _membershipPlanLinks(_plans, memberships);
    final planIds = _plans.map((plan) => plan.id).toSet();
    final unassigned =
        !_plansLoading &&
            _plansError == null &&
            memberships != null &&
            bills != null &&
            ![
              _planRecords,
              _membershipRecords,
              _membershipBills,
            ].whereType<BusinessRecords>().any((data) => data.isFromCache)
        ? bills
              .where(_isVerifiedBill)
              .where((bill) => !planIds.contains(_billPlanId(bill, planLinks)))
              .length
        : 0;
    return BusinessPageBody(
      children: [
        BusinessPageHeader(
          title: hasRewardPlan ? 'Membership' : 'Membership plans',
        ),
        BusinessDataFreshness(
          sources: [_planRecords, _membershipRecords, _membershipBills],
        ),
        if (!hasRewardPlan) ...[
          const SizedBox(height: 14),
          _MemberTotal(count: _memberCount, onTrack: _showPlansTracking),
        ],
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
            TextButton(
              onPressed: _loadBusinessData,
              child: const Text('Retry'),
            ),
          ] else if (!_hasMembership)
            const BusinessEmptyState(
              title: 'No memberships yet',
              message: 'Create your business membership to get started.',
            ),
          if (_plans.isNotEmpty && !hasRewardPlan) ...[
            BusinessSectionHeading(
              title: _plans.length == 1
                  ? 'Your membership'
                  : 'Your memberships',
            ),
            const SizedBox(height: 10),
          ],
          for (final plan in _plans)
            Padding(
              padding: const EdgeInsets.only(bottom: 12),
              child: plan.rewards != null
                  ? _RewardManagementCard(
                      key: ValueKey('business-plan-${plan.id}'),
                      plan: widget.canPublish
                          ? plan
                          : plan.copyWith(enabled: false),
                      overview: _membershipOverview(
                        plan,
                        memberships,
                        bills,
                        planLinks,
                      ),
                      membersLoading:
                          memberships == null && _subscriptionsError == null,
                      billsLoading:
                          _membershipBillsLoading ||
                          (memberships == null && _subscriptionsError == null),
                      onPreview: () => _showPurchasePlanDetails(plan),
                      onEdit: widget.canManage
                          ? () => _openMembershipEditor(plan)
                          : null,
                      onMembers: () => _showMembershipMembers(plan),
                      onSettings: () => _showMembershipSettings(plan),
                    )
                  : _AnnualMembershipCard(
                      plan: widget.canPublish
                          ? plan
                          : plan.copyWith(enabled: false),
                      business: _business,
                      onEdit: widget.canManage
                          ? () => _openMembershipEditor(plan)
                          : null,
                      onViewDetails: () => _showPurchasePlanDetails(plan),
                    ),
            ),
          if (unassigned > 0)
            _MembershipPanel(
              children: [BusinessDetailRow('Unassigned bills', '$unassigned')],
            ),
          if (widget.canManage && !hasRewardPlan) ...[
            const SizedBox(height: 8),
            FilledButton(
              onPressed: _canCreateMembership ? _showCreateMembership : null,
              child: const Text('Create membership'),
            ),
            if (_hasMembership && !hasRewardPlan) ...[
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
  }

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
          business: _business,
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

  Future<void> _showPurchasePlanDetails(BusinessMembershipPlan plan) async {
    final edit = await showMembershipPlanPreview(
      context,
      plan,
      business: _business,
      canEdit: widget.canManage,
    );
    if (edit == true && mounted) await _openMembershipEditor(plan);
  }

  Future<void> _showMembershipMembers(BusinessMembershipPlan plan) async {
    final businessId = widget.businessId;
    if (businessId == null) return;
    final records = _repository.watchBusinessSubscriptions(businessId);
    await Navigator.of(context).push<void>(
      businessPageRoute<void>(
        (context) => Scaffold(
          appBar: AppBar(title: const Text('View Members')),
          body: StreamBuilder<List<FirestoreDocument>>(
            stream: records,
            builder: (context, snapshot) {
              final data = BusinessRecords.totalsSource(snapshot.data);
              final links = _membershipPlanLinks(_plans, data);
              final members = _recordsForPlan(plan, data, links);
              return BusinessPageBody(
                children: [
                  if (!snapshot.hasError && data == null)
                    const SkeletonRows(label: 'Loading members', lines: 3)
                  else if (snapshot.hasError)
                    const BusinessEmptyState(
                      title: 'Member records unavailable',
                      message: 'Verified business subscription records could not be loaded.',
                    )
                  else if (members.isEmpty)
                    const BusinessEmptyState(
                      title: 'Member records unavailable',
                      message: 'There are no verified business subscription records for this plan.',
                    )
                  else
                    for (final member in members.map(
                      (record) => BusinessSubscription.fromFirestore(
                        id: record.id,
                        data: record.data,
                      ),
                    ))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: _SubscriptionCard(
                          subscription: member,
                          onTap: () => _showSubscriptionDetails(member),
                        ),
                      ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }

  Future<void> _showMembershipSettings(BusinessMembershipPlan plan) async {
    final edit = await Navigator.of(context).push<bool>(
      businessPageRoute<bool>(
        (context) => Scaffold(
          appBar: AppBar(title: const Text('Membership Settings')),
          body: BusinessPageBody(
            children: [
              _MembershipPanel(
                children: [
                  BusinessDetailRow('Membership', plan.name),
                  BusinessDetailRow(
                    'Availability',
                    plan.enabled && widget.canPublish ? 'Active' : 'Inactive',
                  ),
                  BusinessDetailRow(
                    'Bank verification',
                    widget.canPublish ? 'Verified' : 'Required to publish',
                  ),
                ],
              ),
              const SizedBox(height: 10),
              if (widget.canManage)
                FilledButton(
                  onPressed: () => Navigator.pop(context, true),
                  child: const Text('Edit Membership'),
                ),
              OutlinedButton(
                onPressed: _showPlansTracking,
                child: const Text('Plans tracking'),
              ),
            ],
          ),
        ),
      ),
    );
    if (edit == true && mounted) await _openMembershipEditor(plan);
  }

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
                  BusinessStatusBadge(
                    label: subscription.statusAt(DateTime.now()).label,
                  ),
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

typedef _MembershipOverview = ({
  int? totalMembers,
  int? activeMembers,
  int? spendingPaise,
  int? discountsPaise,
  int? verifiedBills,
  int? refundsPaise,
});

List<FirestoreDocument> _recordsForPlan(
  BusinessMembershipPlan plan,
  List<FirestoreDocument>? records,
  Map<String, String> planLinks,
) => [
  for (final record in records ?? const <FirestoreDocument>[])
    if (planLinks[_membershipRecordId(record)] == plan.id) record,
];

String _membershipRecordId(FirestoreDocument record) {
  final id = record.data['membershipId'];
  if (id is String && id.isNotEmpty) return id;
  if (record.data['source'] == 'subberry_customer_membership' &&
      record.id.startsWith('subberry_')) {
    return record.id.substring('subberry_'.length);
  }
  return record.id;
}

Map<String, String> _membershipPlanLinks(
  List<BusinessMembershipPlan> plans,
  List<FirestoreDocument>? records,
) {
  final names = <String, List<String>>{};
  for (final plan in plans) {
    names.putIfAbsent(plan.name, () => []).add(plan.id);
  }
  final links = <String, String>{};
  for (final record in records ?? const <FirestoreDocument>[]) {
    final planId = record.data['planId'];
    final matches = names[record.data['planName']];
    if (planId is String && planId.isNotEmpty) {
      links[_membershipRecordId(record)] = planId;
    } else if (matches?.length == 1) {
      links[_membershipRecordId(record)] = matches!.single;
    }
  }
  return links;
}

String? _billPlanId(FirestoreDocument bill, Map<String, String> planLinks) {
  final planId = bill.data['planId'];
  return planId is String && planId.isNotEmpty
      ? planId
      : planLinks[bill.data['membershipId']];
}

bool _isVerifiedBill(FirestoreDocument bill) =>
    bill.data['source'] == 'subberry_bill_checkout' &&
    bill.data['paymentVerificationStatus'] == 'verified' &&
    const {
      'successful',
      'partially_refunded',
      'refunded',
    }.contains(bill.data['status']);

_MembershipOverview _membershipOverview(
  BusinessMembershipPlan plan,
  List<FirestoreDocument>? records,
  List<FirestoreDocument>? transactions,
  Map<String, String> planLinks,
) {
  final members = <String>{};
  final active = <String>{};
  final now = DateTime.now();
  var completeMemberIds = true;
  var completeStatuses = true;
  for (final record in _recordsForPlan(plan, records, planLinks)) {
    final data = record.data;
    final customerId = data['customerId'] ?? data['customerUid'] ?? data['uid'];
    if (customerId is! String || customerId.trim().isEmpty) {
      completeMemberIds = false;
      continue;
    }
    members.add(customerId);
    final subscription = BusinessSubscription.fromFirestore(
      id: record.id,
      data: data,
    );
    if (subscription.status == SubscriptionStatus.unknown) {
      completeStatuses = false;
    }
    if (subscription.statusAt(now) == SubscriptionStatus.active) {
      active.add(customerId);
    }
  }

  var spending = 0;
  var discounts = 0;
  var billCount = 0;
  var refunds = 0;
  var billsAvailable = transactions != null;
  var completeSpending = true;
  var completeDiscounts = true;
  var completeRefunds = true;
  for (final transaction in transactions ?? const <FirestoreDocument>[]) {
    if (!_isVerifiedBill(transaction)) continue;
    final data = transaction.data;
    final planId = _billPlanId(transaction, planLinks);
    if (planId == null && records == null && data['membershipId'] != null) {
      billsAvailable = false;
    }
    if (planId != plan.id) continue;
    billCount++;
    final paid = data['finalAmountPaise'];
    final refund = data['amountRefundedPaise'];
    final discount = data['discountPaise'];
    if (refund is int && refund >= 0) {
      refunds += refund;
    } else {
      completeRefunds = false;
    }
    if (paid is int && refund is int && paid >= refund && refund >= 0) {
      spending += paid - refund;
    } else {
      completeSpending = false;
    }
    if (discount is int && discount >= 0) {
      discounts += discount;
    } else {
      completeDiscounts = false;
    }
  }

  final membersAvailable = records != null && completeMemberIds;
  return (
    totalMembers: membersAvailable ? members.length : null,
    activeMembers: membersAvailable && completeStatuses ? active.length : null,
    spendingPaise: billsAvailable && completeSpending ? spending : null,
    discountsPaise: billsAvailable && completeDiscounts ? discounts : null,
    verifiedBills: billsAvailable ? billCount : null,
    refundsPaise: billsAvailable && completeRefunds ? refunds : null,
  );
}

class _MembershipPanel extends StatelessWidget {
  const _MembershipPanel({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Material(
    color: SubberryColors.paper,
    borderRadius: BorderRadius.circular(14),
    child: Padding(
      padding: const EdgeInsets.all(12),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class _MembershipOverviewGrid extends StatelessWidget {
  const _MembershipOverviewGrid({
    required this.data,
    required this.membersLoading,
    required this.billsLoading,
  });
  final _MembershipOverview data;
  final bool membersLoading;
  final bool billsLoading;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final localizations = MaterialLocalizations.of(context);
    final metrics = [
      (
        'Total members',
        Icons.people_outline,
        data.totalMembers == null
            ? null
            : localizations.formatDecimal(data.totalMembers!),
      ),
      (
        'Active members',
        Icons.person_outline,
        data.activeMembers == null
            ? null
            : localizations.formatDecimal(data.activeMembers!),
      ),
      (
        'Member spending',
        spendRewardsIcon,
        data.spendingPaise == null
            ? null
            : _rewardCurrency(data.spendingPaise!),
      ),
      (
        'Discounts given',
        Icons.percent_rounded,
        data.discountsPaise == null
            ? null
            : _rewardCurrency(data.discountsPaise!),
      ),
      (
        'Verified bills',
        Icons.receipt_long_outlined,
        data.verifiedBills == null
            ? null
            : localizations.formatDecimal(data.verifiedBills!),
      ),
      (
        'Refunds',
        Icons.currency_rupee_rounded,
        data.refundsPaise == null ? null : _rewardCurrency(data.refundsPaise!),
      ),
    ];
    Widget metric(int index) {
      final (label, icon, value) = metrics[index];
      final loading = index < 2 ? membersLoading : billsLoading;
      return Expanded(
        child: _MembershipPanel(
          children: [
            Icon(icon, size: 17, color: SubberryColors.action),
            const SizedBox(height: 5),
            Text(
              value ?? (loading ? 'Loading…' : 'Unavailable'),
              style: value == null
                  ? theme.bodyMedium?.copyWith(color: SubberryColors.muted)
                  : theme.titleMedium,
            ),
            const SizedBox(height: 2),
            Text(label, style: theme.bodySmall),
          ],
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text('Membership Overview', style: theme.titleMedium),
        const SizedBox(height: 8),
        for (var index = 0; index < metrics.length; index += 2) ...[
          Row(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              metric(index),
              const SizedBox(width: 6),
              metric(index + 1),
            ],
          ),
          const SizedBox(height: 6),
        ],
        Text(
          'Member counts use verified subscriptions for this plan. Spending and discounts use verified member bills for this business.',
          style: theme.bodySmall?.copyWith(color: SubberryColors.muted),
        ),
      ],
    );
  }
}

class _RewardManagementCard extends StatelessWidget {
  const _RewardManagementCard({
    super.key,
    required this.plan,
    required this.overview,
    required this.membersLoading,
    required this.billsLoading,
    required this.onPreview,
    required this.onEdit,
    required this.onMembers,
    required this.onSettings,
  });

  final BusinessMembershipPlan plan;
  final _MembershipOverview overview;
  final bool membersLoading;
  final bool billsLoading;
  final VoidCallback onPreview, onMembers, onSettings;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final rewards = plan.rewards!;
    final theme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        _NavyMembershipCard(
          children: [
            Row(
              children: [
                const Expanded(child: Text('Annual membership')),
                Icon(
                  Icons.circle,
                  size: 7,
                  color: plan.enabled
                      ? SubberryColors.successSurface
                      : SubberryColors.accent,
                ),
                const SizedBox(width: 5),
                Text(plan.enabled ? 'Active' : 'Inactive'),
              ],
            ),
            const SizedBox(height: 8),
            Text(
              plan.name,
              style: theme.titleLarge?.copyWith(color: SubberryColors.paper),
            ),
            const SizedBox(height: 6),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      const Text('Maximum discount'),
                      Text(
                        '${MembershipRewards.maximumDiscount}%',
                        style: theme.headlineMedium?.copyWith(
                          color: SubberryColors.paper,
                        ),
                      ),
                    ],
                  ),
                ),
                const Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [Text('₹1 annual fee'), Text('12 months')],
                ),
              ],
            ),
            const SizedBox(height: 10),
            Semantics(
              label:
                  '$spendRewardsLabel ${rewards.totalValueWeight}%, $loyaltyStreakLabel ${rewards.loyaltyWeight}%',
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: SizedBox(
                  height: 6,
                  child: Row(
                    crossAxisAlignment: CrossAxisAlignment.stretch,
                    children: [
                      if (rewards.totalValueWeight > 0)
                        Expanded(
                          flex: rewards.totalValueWeight,
                          child: const ColoredBox(color: SubberryColors.paper),
                        ),
                      if (rewards.loyaltyWeight > 0)
                        Expanded(
                          flex: rewards.loyaltyWeight,
                          child: const ColoredBox(color: SubberryColors.accent),
                        ),
                    ],
                  ),
                ),
              ),
            ),
            const SizedBox(height: 8),
            _NavyMembershipPair(
              leftLabel: spendRewardsLabel,
              leftValue: _weightLabel(rewards.totalValueWeight),
              rightLabel: loyaltyStreakLabel,
              rightValue: _weightLabel(rewards.loyaltyWeight),
            ),
            const Divider(height: 20, color: Colors.white24),
            _NavyMembershipPair(
              leftLabel: 'Minimum purchase',
              leftValue: _rewardCurrency(rewards.minimumBillPaise),
              rightLabel: 'Annual spending target',
              rightValue: _rewardCurrency(rewards.annualSpendingTargetPaise),
            ),
          ],
        ),
        const SizedBox(height: 12),
        _MembershipOverviewGrid(
          data: overview,
          membersLoading: membersLoading,
          billsLoading: billsLoading,
        ),
        const SizedBox(height: 10),
        _MembershipPanel(
          children: [
            _managementLink(Icons.people_outline, 'View Members', onMembers),
            const Divider(height: 1),
            _managementLink(
              Icons.settings_outlined,
              'Membership Settings',
              onSettings,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _MembershipActionRow(
          secondaryLabel: 'Preview',
          onSecondary: onPreview,
          primaryLabel: onEdit == null ? null : 'Edit Membership',
          onPrimary: onEdit,
        ),
      ],
    );
  }

  Widget _managementLink(IconData icon, String title, VoidCallback onTap) =>
      ListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        visualDensity: VisualDensity.compact,
        leading: Icon(icon, size: 18, color: SubberryColors.action),
        title: Text(title),
        trailing: const Icon(Icons.chevron_right, size: 18),
        onTap: onTap,
      );
}

class _NavyMembershipCard extends StatelessWidget {
  const _NavyMembershipCard({required this.children});
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.action,
      borderRadius: BorderRadius.circular(16),
    ),
    child: DefaultTextStyle.merge(
      style: const TextStyle(color: SubberryColors.paper),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );
}

class _NavyMembershipPair extends StatelessWidget {
  const _NavyMembershipPair({
    required this.leftLabel,
    required this.leftValue,
    required this.rightLabel,
    required this.rightValue,
  });
  final String leftLabel, leftValue, rightLabel, rightValue;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Expanded(child: _column(leftLabel, leftValue, TextAlign.start)),
      const SizedBox(width: 8),
      Expanded(child: _column(rightLabel, rightValue, TextAlign.end)),
    ],
  );

  Widget _column(String label, String value, TextAlign alignment) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(
        label,
        textAlign: alignment,
        style: const TextStyle(color: Colors.white70, fontSize: 12),
      ),
      const SizedBox(height: 3),
      Text(
        value,
        textAlign: alignment,
        style: const TextStyle(fontWeight: FontWeight.w700),
      ),
    ],
  );
}

class _MembershipActionRow extends StatelessWidget {
  const _MembershipActionRow({
    required this.secondaryLabel,
    required this.onSecondary,
    this.primaryLabel,
    this.onPrimary,
  });

  final String secondaryLabel;
  final VoidCallback? onSecondary;
  final String? primaryLabel;
  final VoidCallback? onPrimary;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: OutlinedButton(
          onPressed: onSecondary,
          style: OutlinedButton.styleFrom(
            padding: const EdgeInsets.symmetric(horizontal: 8),
          ),
          child: Text(secondaryLabel, textAlign: TextAlign.center),
        ),
      ),
      if (primaryLabel case final label?) ...[
        const SizedBox(width: 8),
        Expanded(
          flex: 2,
          child: FilledButton(
            onPressed: onPrimary,
            style: FilledButton.styleFrom(
              backgroundColor: SubberryColors.accent,
              foregroundColor: SubberryColors.action,
              padding: const EdgeInsets.symmetric(horizontal: 8),
            ),
            child: Text(label, textAlign: TextAlign.center),
          ),
        ),
      ],
    ],
  );
}

class _AnnualMembershipCard extends StatelessWidget {
  const _AnnualMembershipCard({
    required this.plan,
    required this.business,
    required this.onViewDetails,
    this.onEdit,
  });

  final BusinessMembershipPlan plan;
  final Map<String, dynamic> business;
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

    return Card(
      margin: EdgeInsets.zero,
      clipBehavior: Clip.antiAlias,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _MembershipHero(plan: plan, business: business),
          Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      child: _AnnualPlanMetric(
                        icon: Icons.card_giftcard,
                        value: '₹1 / year',
                        label: 'Membership fee',
                        color: SubberryColors.selection,
                      ),
                    ),
                    const SizedBox(width: 8),
                    Expanded(
                      child: _AnnualPlanMetric(
                        icon: Icons.percent,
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
                        value: _durationLabel(terms.validity),
                        label: 'Validity',
                        color: SubberryColors.selection,
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                _MembershipInfoRow(
                  icon: Icons.shopping_cart_outlined,
                  label: 'Minimum purchase',
                  value: '₹${_rupees(terms.minimumBillPaise)}',
                ),
                _MembershipInfoRow(
                  icon: Icons.layers_outlined,
                  label: 'Reward progression',
                  value:
                      'Silver ${terms.silverVisits} · Gold +${terms.goldVisits} · Platinum +${terms.platinumVisits}',
                ),
                _MembershipInfoRow(
                  icon: Icons.schedule_outlined,
                  label: 'Inactivity rule',
                  value:
                      'One tier down after ${terms.inactivityPeriodDays} days',
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: OutlinedButton.icon(
                        onPressed: onViewDetails,
                        icon: const Icon(Icons.visibility_outlined),
                        label: const Text('View details'),
                      ),
                    ),
                    if (onEdit != null) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: FilledButton.icon(
                          onPressed: onEdit,
                          icon: const Icon(Icons.edit_outlined),
                          label: const Text('Edit'),
                        ),
                      ),
                    ],
                  ],
                ),
              ],
            ),
          ),
        ],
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
                  BusinessStatusBadge(
                    label: subscription.statusAt(DateTime.now()).label,
                  ),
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
  if (plan.rewards case final rewards?) {
    return [
      '₹1 annual membership · 0%–20% discount',
      'Minimum purchase ${_rewardCurrency(rewards.minimumBillPaise)}',
      'Annual spending target ${_rewardCurrency(rewards.annualSpendingTargetPaise)}',
    ];
  }
  if (plan.discountTerms case final terms?) {
    return [
      'Annual fee: ₹1 · ${_durationLabel(terms.validity)}',
      'Starting discount ${_percent(terms.startingDiscountPercent)}% · maximum ${_percent(terms.maximumDiscountPercent)}%',
      'Minimum order: ${_rupees(terms.minimumBillPaise)}',
      'Silver ${terms.silverVisits} visits · Gold +${terms.goldVisits} · Platinum +${terms.platinumVisits}',
      'One tier down after ${terms.inactivityPeriodDays} inactive days',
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

Future<bool?> showMembershipPlanPreview(
  BuildContext context,
  BusinessMembershipPlan plan, {
  Map<String, dynamic> business = const {},
  bool canEdit = false,
  String? submitLabel,
  Future<void> Function()? onSave,
}) async {
  if (plan.rewards != null) {
    return Navigator.of(context).push<bool>(
      businessPageRoute<bool>(
        (_) => _RewardPlanPreview(
          plan: plan,
          business: business,
          canEdit: canEdit,
          submitLabel: submitLabel,
          onSave: onSave,
        ),
      ),
    );
  }
  final terms = plan.discountTerms;
  await showModalBottomSheet<void>(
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
                _MembershipPreviewContent(
                  plan: plan,
                  terms: terms,
                  business: business,
                ),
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
  return null;
}

class _MembershipHero extends StatelessWidget {
  const _MembershipHero({required this.plan, required this.business});
  final BusinessMembershipPlan plan;
  final Map<String, dynamic> business;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(16),
    decoration: const BoxDecoration(
      gradient: LinearGradient(colors: [Color(0xff3c2b81), Color(0xff7456bc)]),
    ),
    child: Row(
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox.square(
            dimension: 46,
            child:
                (business['imageUrl'] is String &&
                    (business['imageUrl'] as String).trim().isNotEmpty)
                ? Image.network(
                    business['imageUrl'] as String,
                    fit: BoxFit.cover,
                    errorBuilder: (_, _, _) => const _BusinessLogoFallback(),
                  )
                : const _BusinessLogoFallback(),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                (business['name'] is String &&
                        (business['name'] as String).trim().isNotEmpty)
                    ? (business['name'] as String).trim()
                    : 'Your business',
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 17,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const Text(
                'Membership rewards',
                style: TextStyle(color: Colors.white, fontSize: 12),
              ),
            ],
          ),
        ),
        const SizedBox(width: 8),
        BusinessStatusBadge(label: plan.enabled ? 'Available' : 'Unavailable'),
      ],
    ),
  );
}

class _BusinessLogoFallback extends StatelessWidget {
  const _BusinessLogoFallback();

  @override
  Widget build(BuildContext context) => const ColoredBox(
    color: Color(0x33ffffff),
    child: Icon(Icons.storefront_outlined, color: Colors.white, size: 26),
  );
}

class _MembershipInfoRow extends StatelessWidget {
  const _MembershipInfoRow({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.symmetric(vertical: 9),
    decoration: const BoxDecoration(
      border: Border(bottom: BorderSide(color: SubberryColors.line)),
    ),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Icon(icon, size: 19, color: SubberryColors.ink),
        const SizedBox(width: 9),
        Expanded(
          child: Text(
            label,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w600),
          ),
        ),
        const SizedBox(width: 8),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
          ),
        ),
      ],
    ),
  );
}

class _MembershipPreviewContent extends StatelessWidget {
  const _MembershipPreviewContent({
    required this.plan,
    required this.terms,
    required this.business,
  });
  final BusinessMembershipPlan plan;
  final MembershipDiscountTerms terms;
  final Map<String, dynamic> business;

  @override
  Widget build(BuildContext context) {
    final visits = [
      0,
      terms.silverVisits,
      terms.silverVisits + terms.goldVisits,
      terms.silverVisits + terms.goldVisits + terms.platinumVisits,
    ];
    const names = ['Bronze', 'Silver', 'Gold', 'Platinum'];
    const colors = [
      Color(0xfffae8dc),
      Color(0xffe5edf7),
      Color(0xfffff1c7),
      Color(0xffebe5fa),
    ];
    const icons = [
      Icons.military_tech,
      Icons.workspace_premium,
      Icons.emoji_events,
      Icons.diamond,
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(14),
          child: _MembershipHero(plan: plan, business: business),
        ),
        const SizedBox(height: 14),
        LayoutBuilder(
          builder: (context, constraints) {
            final columns =
                constraints.maxWidth >=
                    MediaQuery.textScalerOf(context).scale(340)
                ? 4
                : 2;
            final width = (constraints.maxWidth - (columns - 1) * 8) / columns;
            return Wrap(
              spacing: 8,
              runSpacing: 8,
              children: [
                for (var i = 0; i < names.length; i++)
                  Container(
                    width: width,
                    padding: const EdgeInsets.symmetric(
                      horizontal: 6,
                      vertical: 12,
                    ),
                    decoration: BoxDecoration(
                      color: colors[i],
                      borderRadius: BorderRadius.circular(14),
                    ),
                    child: Column(
                      children: [
                        Icon(icons[i], color: SubberryColors.action, size: 24),
                        const SizedBox(height: 6),
                        Text(
                          names[i],
                          textAlign: TextAlign.center,
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 12,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          '${(terms.startingDiscountPercent + (terms.maximumDiscountPercent - terms.startingDiscountPercent) * i / 3).round()}%',
                          style: const TextStyle(
                            fontWeight: FontWeight.w800,
                            fontSize: 18,
                          ),
                        ),
                        const SizedBox(height: 4),
                        Text(
                          i == 0 ? 'On joining' : 'After ${visits[i]} visits',
                          textAlign: TextAlign.center,
                          style: const TextStyle(fontSize: 10),
                        ),
                      ],
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 14),
        _MembershipInfoRow(
          icon: Icons.shopping_cart_outlined,
          label: 'Minimum purchase amount',
          value: '₹${_rupees(terms.minimumBillPaise)}',
        ),
        _MembershipInfoRow(
          icon: Icons.calendar_month_outlined,
          label: 'Validity',
          value: _durationLabel(terms.validity),
        ),
        _MembershipInfoRow(
          icon: Icons.schedule_outlined,
          label: 'Inactivity rule',
          value: 'One tier down after ${terms.inactivityPeriodDays} days',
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
    required this.business,
    required this.canPublish,
    required this.onSave,
  });

  final BusinessMembershipPlan? plan;
  final Map<String, dynamic> business;
  final bool canPublish;
  final Future<void> Function(BusinessMembershipPlan) onSave;

  @override
  State<_CreateMembershipForm> createState() => _CreateMembershipFormState();
}

class _CreateMembershipFormState extends State<_CreateMembershipForm> {
  final _formKey = GlobalKey<FormState>();
  late int _minimumBillPaise =
      widget.plan?.rewards?.minimumBillPaise ??
      widget.plan?.discountTerms?.minimumBillPaise ??
      widget.plan?.levelUpTerms?.minimumBillPaise ??
      0;
  late final _minimumBill = TextEditingController(
    text: _rupees(_minimumBillPaise),
  );
  late int _totalValueWeight = widget.plan?.rewards?.totalValueWeight ?? 60;
  late final _spendWeightInput = TextEditingController(
    text: _totalValueWeight.toString(),
  );
  late final _loyaltyWeightInput = TextEditingController(
    text: (100 - _totalValueWeight).toString(),
  );
  late int _annualTargetPaise =
      widget.plan?.rewards?.annualSpendingTargetPaise ?? 6000000;
  late final _annualTarget = TextEditingController(
    text: _rupees(_annualTargetPaise),
  );
  late bool _available = widget.canPublish && (widget.plan?.enabled ?? true);
  bool _saving = false;
  String? _saveError;

  MembershipRewards get _rewards => MembershipRewards(
    minimumBillPaise: _minimumBillPaise,
    totalValueWeight: _totalValueWeight,
    annualSpendingTargetPaise: _annualTargetPaise,
  );

  @override
  void dispose() {
    _minimumBill.dispose();
    _spendWeightInput.dispose();
    _loyaltyWeightInput.dispose();
    _annualTarget.dispose();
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

  Widget _buildForm() => SingleChildScrollView(
    padding: const EdgeInsets.fromLTRB(14, 6, 14, 12),
    child: Form(
      key: _formKey,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          _formSection([
            _sectionTitle('Membership details', Icons.card_membership_outlined),
            const SizedBox(height: 6),
            const Text('Annual membership fee: ₹1'),
            const Text('Membership validity: 1 year'),
          ]),
          const SizedBox(height: 8),
          _formSection([
            _sectionTitle(
              'Discount rules',
              Icons.percent_rounded,
              info: _MembershipSectionInfo.discountRules,
            ),
            const SizedBox(height: 8),
            _minimumBillControls(),
            const SizedBox(height: 6),
            const Text('Fixed discount range  0%–20%'),
          ]),
          const SizedBox(height: 8),
          _formSection([
            _sectionTitle(
              'Reward distribution',
              Icons.layers_outlined,
              info: _MembershipSectionInfo.rewardDistribution,
            ),
            const SizedBox(height: 8),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Expanded(
                  child: _RewardWeight(
                    label: spendRewardsLabel,
                    icon: spendRewardsIcon,
                    weight: _totalValueWeight,
                    input: _rewardWeightField(
                      label: spendRewardsLabel,
                      controller: _spendWeightInput,
                    ),
                  ),
                ),
                const SizedBox(width: 6),
                Expanded(
                  child: _RewardWeight(
                    label: loyaltyStreakLabel,
                    icon: loyaltyStreakIcon,
                    weight: _rewards.loyaltyWeight,
                    trailing: true,
                    input: _rewardWeightField(
                      label: loyaltyStreakLabel,
                      controller: _loyaltyWeightInput,
                      editingLoyalty: true,
                    ),
                  ),
                ),
              ],
            ),
            SliderTheme(
              data: SliderTheme.of(context).copyWith(
                trackHeight: 8,
                tickMarkShape: SliderTickMarkShape.noTickMark,
              ),
              child: Slider(
                key: const ValueKey('Reward distribution'),
                value: _totalValueWeight.toDouble(),
                max: 100,
                divisions: 100,
                activeColor: SubberryColors.action,
                inactiveColor: SubberryColors.accent,
                label: '$_totalValueWeight% $spendRewardsLabel',
                semanticFormatterCallback: (value) =>
                    '${value.round()}% $spendRewardsLabel, ${100 - value.round()}% $loyaltyStreakLabel',
                onChanged: _saving
                    ? null
                    : (value) => _setRewardWeight(value.round()),
              ),
            ),
            Text(
              'Combined maximum discount  20%',
              style: Theme.of(context).textTheme.labelMedium,
            ),
          ]),
          const SizedBox(height: 8),
          _formSection([
            _sectionTitle(
              spendRewardsLabel,
              spendRewardsIcon,
              maximum: _rewards.discount(MembershipRewards.steps, 0),
              info: _MembershipSectionInfo.spendRewards,
            ),
            const SizedBox(height: 8),
            _spendingTargetControls(),
            const SizedBox(height: 8),
            Text(
              '12 spending checkpoints',
              style: Theme.of(context).textTheme.labelLarge,
            ),
            const SizedBox(height: 5),
            _SpendMilestones(rewards: _rewards),
          ]),
          const SizedBox(height: 8),
          _formSection([
            _sectionTitle(
              loyaltyStreakLabel,
              loyaltyStreakIcon,
              maximum: _rewards.discount(0, MembershipRewards.steps),
              info: _MembershipSectionInfo.loyaltyStreak,
            ),
            const SizedBox(height: 8),
            _LoyaltyJourney(rewards: _rewards),
            const SizedBox(height: 8),
            const _LoyaltyStreakRules(),
          ]),
          const SizedBox(height: 8),
          _formSection([_availabilityControl()]),
        ],
      ),
    ),
  );

  Widget _rewardWeightField({
    required String label,
    required TextEditingController controller,
    bool editingLoyalty = false,
  }) => SizedBox(
    width: 96,
    child: Semantics(
      label: '$label weight',
      child: TextFormField(
        key: ValueKey('$label weight'),
        controller: controller,
        enabled: !_saving,
        keyboardType: TextInputType.number,
        textInputAction: TextInputAction.done,
        autovalidateMode: AutovalidateMode.onUserInteraction,
        style: Theme.of(context).textTheme.titleLarge?.copyWith(
          color: SubberryColors.action,
          fontWeight: FontWeight.w800,
        ),
        decoration: _fieldDecoration(null).copyWith(suffixText: '%'),
        validator: (value) =>
            _parseRewardWeight(value) == null ? 'Enter 0–100.' : null,
        onChanged: (value) {
          final weight = _parseRewardWeight(value);
          if (weight != null) {
            _setRewardWeight(
              editingLoyalty ? 100 - weight : weight,
              edited: controller,
            );
          }
        },
      ),
    ),
  );

  int? _parseRewardWeight(String? value) {
    if (value == null || !RegExp(r'^\d{1,3}$').hasMatch(value)) return null;
    final weight = int.parse(value);
    return weight <= 100 ? weight : null;
  }

  void _setRewardWeight(int spendWeight, {TextEditingController? edited}) {
    setState(() {
      _totalValueWeight = spendWeight;
      final spendText = spendWeight.toString();
      final loyaltyText = (100 - spendWeight).toString();
      if (edited != _spendWeightInput && _spendWeightInput.text != spendText) {
        _spendWeightInput.text = spendText;
      }
      if (edited != _loyaltyWeightInput &&
          _loyaltyWeightInput.text != loyaltyText) {
        _loyaltyWeightInput.text = loyaltyText;
      }
    });
  }

  Widget _spendingTargetControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Expanded(
            child: Padding(
              padding: const EdgeInsets.only(top: 9),
              child: Text(
                'Annual spending target',
                style: Theme.of(context).textTheme.labelLarge,
              ),
            ),
          ),
          const SizedBox(width: 8),
          SizedBox(
            width: 128,
            child: Semantics(
              label: 'Annual spending target amount',
              child: TextFormField(
                key: const ValueKey('Annual spending target amount'),
                controller: _annualTarget,
                enabled: !_saving,
                keyboardType: const TextInputType.numberWithOptions(
                  decimal: true,
                ),
                textInputAction: TextInputAction.done,
                autovalidateMode: AutovalidateMode.onUserInteraction,
                decoration: _fieldDecoration(null).copyWith(prefixText: '₹ '),
                validator: (value) => _validAnnualTarget(value) == null
                    ? 'Enter ₹1,000–₹1,20,000.'
                    : null,
                onChanged: (value) {
                  final target = _validAnnualTarget(value);
                  if (target != null) {
                    setState(() => _annualTargetPaise = target);
                  }
                },
              ),
            ),
          ),
        ],
      ),
      Slider(
        key: const ValueKey('Annual spending target'),
        value: _annualTargetPaise / 100,
        min: MembershipRewards.minimumTargetRupees.toDouble(),
        max: MembershipRewards.maximumTargetRupees.toDouble(),
        label: _rewardCurrency(_annualTargetPaise),
        semanticFormatterCallback: (value) =>
            'Annual spending target ${_rewardCurrency((value * 100).round())}',
        onChanged: _saving
            ? null
            : (value) {
                final target = (value / 1000).round() * 100000;
                setState(() {
                  _annualTargetPaise = target;
                  _annualTarget.text = _rupees(target);
                });
              },
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(
            _rewardCurrency(MembershipRewards.minimumTargetRupees * 100),
            style: Theme.of(context).textTheme.bodySmall,
          ),
          Text(
            _rewardCurrency(MembershipRewards.maximumTargetRupees * 100),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ],
  );

  int? _validAnnualTarget(String? value) {
    final amount = _parsePaise(value);
    if (amount == null ||
        amount < MembershipRewards.minimumTargetRupees * 100 ||
        amount > MembershipRewards.maximumTargetRupees * 100) {
      return null;
    }
    return amount;
  }

  Widget _formActions() => DecoratedBox(
    decoration: SubberryStyles.bottomBar,
    child: SafeArea(
      top: false,
      minimum: const EdgeInsets.fromLTRB(14, 6, 14, 8),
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

  Widget _formSection(List<Widget> children) => Card(
    margin: EdgeInsets.zero,
    child: Padding(
      padding: const EdgeInsets.all(10),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: children,
      ),
    ),
  );

  Widget _sectionTitle(
    String label,
    IconData icon, {
    double? maximum,
    _MembershipSectionInfo? info,
  }) => Row(
    children: [
      Container(
        width: 28,
        height: 28,
        decoration: const BoxDecoration(
          color: SubberryColors.selection,
          borderRadius: BorderRadius.all(Radius.circular(11)),
        ),
        child: Icon(icon, size: 16, color: SubberryColors.action),
      ),
      const SizedBox(width: 7),
      Expanded(
        child: Semantics(
          header: true,
          child: Text(label, style: Theme.of(context).textTheme.titleMedium),
        ),
      ),
      if (maximum != null) ...[
        const SizedBox(width: 4),
        Text(
          'Up to ${_rewardPercent(maximum)}',
          style: Theme.of(context).textTheme.labelMedium?.copyWith(
            color: SubberryColors.action,
            fontWeight: FontWeight.w700,
          ),
        ),
      ],
      if (info != null) _MembershipInfoButton(info, enabled: !_saving),
    ],
  );

  Widget _labelledField(String label, Widget field) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      Text(label, style: Theme.of(context).textTheme.labelLarge),
      const SizedBox(height: 6),
      Semantics(label: label, child: field),
    ],
  );

  InputDecoration _fieldDecoration(String? hint) => InputDecoration(
    hintText: hint,
    counterText: '',
    filled: true,
    fillColor: SubberryColors.canvas,
    isDense: true,
    contentPadding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
    errorMaxLines: 2,
  );

  Widget _availabilityControl() => MergeSemantics(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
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
        const SizedBox(height: 4),
        Text(
          !widget.canPublish
              ? 'Verify your bank account to make this membership available.'
              : _available
              ? 'Customers can see and join this membership.'
              : 'Turn on to let customers see and join this membership.',
          style: Theme.of(context).textTheme.bodySmall,
        ),
      ],
    ),
  );

  Widget _minimumBillControls() => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      _labelledField(
        'Minimum purchase amount',
        TextFormField(
          key: const ValueKey('Minimum Purchase Amount'),
          controller: _minimumBill,
          enabled: !_saving,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          textInputAction: TextInputAction.done,
          autovalidateMode: AutovalidateMode.onUserInteraction,
          decoration: _fieldDecoration('Enter amount')
              .copyWith(prefixText: '₹ '),
          validator: (value) => _validMinimumBill(value) == null
              ? 'Enter ₹0–₹5,000 with up to two decimal places.'
              : null,
          onChanged: (value) {
            final amount = _validMinimumBill(value);
            if (amount != null) setState(() => _minimumBillPaise = amount);
          },
        ),
      ),
      Slider(
        key: const ValueKey('Minimum purchase amount slider'),
        value: (_minimumBillPaise / 100).clamp(
          0,
          MembershipRewards.maximumMinimumBillRupees.toDouble(),
        ),
        max: MembershipRewards.maximumMinimumBillRupees.toDouble(),
        label: _rewardCurrency(_minimumBillPaise),
        semanticFormatterCallback: (value) =>
            'Minimum purchase amount ${_rewardCurrency((value * 100).round())}',
        onChanged: _saving
            ? null
            : (value) => setState(() {
                _minimumBillPaise = value.round() * 100;
                _minimumBill.text = _rupees(_minimumBillPaise);
              }),
      ),
      Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text('₹0', style: Theme.of(context).textTheme.bodySmall),
          Text(
            _rewardCurrency(MembershipRewards.maximumMinimumBillRupees * 100),
            style: Theme.of(context).textTheme.bodySmall,
          ),
        ],
      ),
    ],
  );

  int? _validMinimumBill(String? value) {
    final amount = _parsePaise(value);
    return amount != null &&
            amount <= MembershipRewards.maximumMinimumBillRupees * 100
        ? amount
        : null;
  }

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
      rewards: _rewards,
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
      await _submitMembership(membership);
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _saveError = _membershipSaveMessage(error);
      });
    }
  }

  Future<void> _preview() async {
    if (_saving || !_validateForm()) return;
    final membership = _membership();
    final saved = await showMembershipPlanPreview(
      context,
      membership,
      business: widget.business,
      submitLabel: widget.plan == null
          ? 'Create Membership'
          : 'Save Membership',
      onSave: () => _submitMembership(membership),
    );
    if (saved == true && mounted) Navigator.pop(context, true);
  }

  Future<void> _submitMembership(BusinessMembershipPlan plan) =>
      widget.onSave(plan).timeout(const Duration(seconds: 15));
}

String _membershipSaveMessage(Object error) => error is AccountException
    ? error.message
    : 'Could not save this membership. Please try again.';

String _rewardCurrency(int paise) {
  final [whole, ...decimal] = _rupees(paise).split('.');
  final grouped = whole.replaceAllMapped(
    RegExp(r'\B(?=(?:\d{2})*\d{3}$)'),
    (_) => ',',
  );
  return '₹$grouped${decimal.isEmpty ? '' : '.${decimal.single}'}';
}

String _rewardPercent(double value) {
  final percent = value.toStringAsFixed(2).replaceFirst(RegExp(r'\.?0+$'), '');
  return '$percent%';
}

String _weightLabel(int weight) =>
    '$weight% · up to ${_rewardPercent(weight * .2)} off';

class _RewardWeight extends StatelessWidget {
  const _RewardWeight({
    required this.label,
    required this.icon,
    required this.weight,
    required this.input,
    this.trailing = false,
  });

  final String label;
  final IconData icon;
  final int weight;
  final Widget input;
  final bool trailing;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: trailing
        ? CrossAxisAlignment.end
        : CrossAxisAlignment.start,
    children: [
      Row(
        mainAxisAlignment: trailing
            ? MainAxisAlignment.end
            : MainAxisAlignment.start,
        children: [
          Icon(icon, size: 16, color: SubberryColors.action),
          const SizedBox(width: 4),
          Flexible(
            child: Text(label, style: Theme.of(context).textTheme.labelLarge),
          ),
        ],
      ),
      const SizedBox(height: 4),
      input,
      const SizedBox(height: 4),
      Text(
        'Up to ${_rewardPercent(weight * .2)} off',
        style: Theme.of(context).textTheme.bodySmall,
      ),
    ],
  );
}

class _SpendMilestones extends StatelessWidget {
  const _SpendMilestones({required this.rewards, this.inPreview = false});

  final MembershipRewards rewards;
  final bool inPreview;

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.stretch,
    children: [
      if (!inPreview)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Text(
            '+${_rewardPercent(rewards.discount(1, 0))} discount per checkpoint',
            style: Theme.of(context).textTheme.labelLarge,
          ),
        ),
      LayoutBuilder(
        builder: (context, constraints) {
          final columns = inPreview && constraints.maxWidth >= 336 ? 6 : 4;
          final width = constraints.maxWidth / columns;
          final diameter = (width * .7).clamp(0.0, 52.0);
          return Wrap(
            runSpacing: 8,
            children: [
              for (var step = 1; step <= MembershipRewards.steps; step++)
                SizedBox(
                  width: width,
                  child: _RewardMilestone(
                    key: ValueKey('Spend checkpoint $step'),
                    diameter: diameter,
                    inside: _rewardPercent(rewards.discount(step, 0)),
                    below: _rewardCurrency(rewards.checkpointThreshold(step)),
                  ),
                ),
            ],
          );
        },
      ),
    ],
  );
}

class _LoyaltyJourney extends StatelessWidget {
  const _LoyaltyJourney({required this.rewards});

  final MembershipRewards rewards;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const columns = MembershipRewards.steps ~/ 2;
      const rowGap = 8.0;
      final diameter = (constraints.maxWidth / columns * .68).clamp(0.0, 40.0);
      return Semantics(
        container: true,
        child: CustomPaint(
          painter: _LoyaltyJourneyPath(diameter: diameter, rowGap: rowGap),
          child: Column(
            children: [
              for (var row = 0; row < 2; row++) ...[
                if (row > 0) const SizedBox(height: rowGap),
                Row(
                  textDirection: TextDirection.ltr,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (var column = 0; column < columns; column++)
                      Expanded(
                        child: _checkpoint(
                          row == 0
                              ? column + 1
                              : MembershipRewards.steps - column,
                          diameter,
                        ),
                      ),
                  ],
                ),
              ],
            ],
          ),
        ),
      );
    },
  );

  Widget _checkpoint(int step, double diameter) => _RewardMilestone(
    key: ValueKey('Loyalty level $step'),
    diameter: diameter,
    inside: '$step',
    below: _rewardPercent(rewards.discount(0, step)),
    sortKey: OrdinalSortKey(step.toDouble()),
  );
}

class _RewardMilestone extends StatelessWidget {
  const _RewardMilestone({
    super.key,
    required this.diameter,
    required this.inside,
    required this.below,
    this.sortKey,
  });

  final double diameter;
  final String inside, below;
  final SemanticsSortKey? sortKey;

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context).textTheme;
    final captionHeight =
        MediaQuery.textScalerOf(context)
            .scale(theme.labelMedium?.fontSize ?? 12) *
        1.4;
    return Semantics(
      container: sortKey != null,
      sortKey: sortKey,
      child: Column(
        children: [
          Container(
            width: diameter,
            height: diameter,
            alignment: Alignment.center,
            padding: const EdgeInsets.all(4),
            decoration: const BoxDecoration(
              color: SubberryColors.selection,
              shape: BoxShape.circle,
            ),
            child: FittedBox(
              fit: BoxFit.scaleDown,
              child: Text(
                inside,
                style: theme.titleSmall?.copyWith(
                  color: SubberryColors.action,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ),
          ),
          const SizedBox(height: 3),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 1),
            child: SizedBox(
              height: captionHeight,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.topCenter,
                child: Text(below, style: theme.labelMedium),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _LoyaltyJourneyPath extends CustomPainter {
  const _LoyaltyJourneyPath({required this.diameter, required this.rowGap});

  final double diameter, rowGap;

  @override
  void paint(Canvas canvas, Size size) {
    final inset = size.width / MembershipRewards.steps;
    final right = size.width - inset;
    final top = diameter / 2;
    final bottom = top + (size.height + rowGap) / 2;
    final bend = size.width - 1;
    final path = Path()
      ..moveTo(inset, top)
      ..lineTo(right, top)
      ..cubicTo(bend, top, bend, bottom, right, bottom)
      ..lineTo(inset, bottom);
    final paint = Paint()
      ..color = SubberryColors.accent.withValues(alpha: .7)
      ..strokeWidth = 1.5
      ..strokeCap = StrokeCap.round
      ..style = PaintingStyle.stroke;
    for (final metric in path.computeMetrics()) {
      for (var start = 0.0; start < metric.length; start += 7) {
        final end = (start + 3).clamp(start, metric.length);
        canvas.drawPath(metric.extractPath(start, end), paint);
      }
    }
  }

  @override
  bool shouldRepaint(_LoyaltyJourneyPath oldDelegate) =>
      diameter != oldDelegate.diameter || rowGap != oldDelegate.rowGap;
}

enum _MembershipSectionInfo {
  discountRules(
    'Discount rules',
    'A bill must meet the minimum purchase amount for the member to receive a '
        'discount and for the visit to count toward their Loyalty Streak.',
  ),
  rewardDistribution(
    'Reward distribution',
    'Enter either percentage or use the slider to split the 20% maximum '
        'discount between Spend Rewards and Loyalty Streak. Changing one weight '
        'adjusts the other so they add up to 100%.',
  ),
  spendRewards(
    spendRewardsLabel,
    'Verified bill payments count toward the annual spending target. Refunds '
    'reduce the spending that counts. Each of the 12 checkpoints adds the same '
    'share of the Spend Rewards discount.',
  ),
  loyaltyStreak(
    loyaltyStreakLabel,
    'Membership months are measured from the date the member joined. The first '
    'eligible visit in each calendar month (India time) earns one level. Extra visits '
    'count toward Spend Rewards only. A missed month drops the streak by one '
    'level, with a minimum of level 0.',
  );

  const _MembershipSectionInfo(this.title, this.description);

  final String title, description;
}

class _MembershipInfoButton extends StatelessWidget {
  const _MembershipInfoButton(this.info, {this.enabled = true});

  final _MembershipSectionInfo info;
  final bool enabled;

  @override
  Widget build(BuildContext context) => IconButton(
    tooltip: 'About ${info.title}',
    icon: const Icon(Icons.info_outline, size: 17),
    iconSize: 17,
    constraints: const BoxConstraints.tightFor(width: 44, height: 44),
    padding: EdgeInsets.zero,
    onPressed: enabled ? () => _showInfo(context) : null,
  );

  Future<void> _showInfo(BuildContext context) async {
    FocusScope.of(context).unfocus();
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      backgroundColor: SubberryColors.paper,
      constraints: const BoxConstraints(maxWidth: SubberryStyles.contentWidth),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => SafeArea(
        top: false,
        child: SingleChildScrollView(
          padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Semantics(
                header: true,
                child: Text(
                  info.title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              const SizedBox(height: 8),
              Text(
                info.description,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
              const SizedBox(height: 16),
              OutlinedButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _LoyaltyStreakRules extends StatelessWidget {
  const _LoyaltyStreakRules();

  @override
  Widget build(BuildContext context) => Column(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      _rule(context, 'Visit once a month', '+1 level', SubberryColors.success),
      const SizedBox(height: 4),
      _rule(context, 'Miss a month', '−1 level', SubberryColors.error),
      const SizedBox(height: 5),
      Text(
        'Eligible visits only',
        style: Theme.of(context).textTheme.bodySmall
            ?.copyWith(color: SubberryColors.muted),
      ),
    ],
  );

  Widget _rule(BuildContext context, String label, String change, Color color) {
    final textTheme = Theme.of(context).textTheme;
    return MergeSemantics(
      child: Row(
        children: [
          Expanded(child: Text(label, style: textTheme.bodyMedium)),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 6),
            child: ExcludeSemantics(child: Text('→')),
          ),
          Text(change, style: textTheme.labelLarge?.copyWith(color: color)),
        ],
      ),
    );
  }
}

class _RewardPlanPreview extends StatefulWidget {
  const _RewardPlanPreview({
    required this.plan,
    required this.business,
    required this.canEdit,
    required this.submitLabel,
    required this.onSave,
  });

  final BusinessMembershipPlan plan;
  final Map<String, dynamic> business;
  final bool canEdit;
  final String? submitLabel;
  final Future<void> Function()? onSave;

  @override
  State<_RewardPlanPreview> createState() => _RewardPlanPreviewState();
}

class _RewardPlanPreviewState extends State<_RewardPlanPreview> {
  bool _saving = false;
  String? _error;

  Future<void> _save() async {
    final save = widget.onSave;
    if (_saving || save == null) return;
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      await save();
      if (mounted) Navigator.pop(context, true);
    } on Exception catch (error) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = _membershipSaveMessage(error);
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final rewards = widget.plan.rewards!;
    final text = Theme.of(context).textTheme;
    final editing = widget.onSave != null;
    return PopScope(
      canPop: !_saving,
      child: Scaffold(
        appBar: AppBar(title: const Text('Membership Preview')),
        body: BusinessPageBody(
          children: [
            _previewHero(text),
            const SizedBox(height: 8),
            _MembershipPanel(
              children: [
                _previewHeading(
                  'Reward Benefits',
                  _MembershipSectionInfo.discountRules,
                ),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _PreviewRewardBenefit(
                        label: spendRewardsLabel,
                        icon: spendRewardsIcon,
                        maximum: rewards.discount(MembershipRewards.steps, 0),
                      ),
                    ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: _PreviewRewardBenefit(
                        label: loyaltyStreakLabel,
                        icon: loyaltyStreakIcon,
                        maximum: rewards.discount(0, MembershipRewards.steps),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                BusinessDetailRow(
                  'Minimum purchase',
                  _rewardCurrency(rewards.minimumBillPaise),
                ),
                BusinessDetailRow(
                  'Annual spending target',
                  _rewardCurrency(rewards.annualSpendingTargetPaise),
                ),
                const BusinessDetailRow(
                  'Monthly visit requirement',
                  '1 eligible visit',
                ),
              ],
            ),
            const SizedBox(height: 8),
            _MembershipPanel(
              children: [
                Text('Reward Journey', style: text.titleMedium),
                _previewHeading(
                  spendRewardsLabel,
                  _MembershipSectionInfo.spendRewards,
                ),
                _SpendMilestones(rewards: rewards, inPreview: true),
                const Divider(height: 18),
                _previewHeading(
                  '12 Loyalty Streak levels',
                  _MembershipSectionInfo.loyaltyStreak,
                ),
                _LoyaltyJourney(rewards: rewards),
              ],
            ),
            if (widget.plan.description.isNotEmpty) ...[
              const SizedBox(height: 8),
              _MembershipPanel(
                children: [
                  Text('Membership terms', style: text.titleMedium),
                  const SizedBox(height: 5),
                  Text(widget.plan.description),
                ],
              ),
            ],
          ],
        ),
        bottomNavigationBar: DecoratedBox(
          decoration: SubberryStyles.bottomBar,
          child: SafeArea(
            top: false,
            minimum: const EdgeInsets.fromLTRB(14, 6, 14, 8),
            child: Center(
              heightFactor: 1,
              child: ConstrainedBox(
                constraints: const BoxConstraints(
                  maxWidth: SubberryStyles.contentWidth,
                ),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    if (_error case final message?)
                      Semantics(
                        liveRegion: true,
                        child: Padding(
                          padding: const EdgeInsets.only(bottom: 6),
                          child: Text(message, textAlign: TextAlign.center),
                        ),
                      ),
                    _MembershipActionRow(
                      secondaryLabel: editing ? 'Edit Details' : 'Close',
                      onSecondary: _saving
                          ? null
                          : () => Navigator.pop(context),
                      primaryLabel: editing
                          ? (_saving ? 'Saving…' : widget.submitLabel)
                          : widget.canEdit
                          ? 'Edit Details'
                          : null,
                      onPrimary: _saving
                          ? null
                          : editing
                          ? _save
                          : () => Navigator.pop(context, true),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _previewHeading(String title, _MembershipSectionInfo info) => Row(
    children: [
      Expanded(
        child: Text(title, style: Theme.of(context).textTheme.titleSmall),
      ),
      _MembershipInfoButton(info),
    ],
  );

  Widget _previewHero(TextTheme text) {
    final name = widget.business['name'];
    final image = widget.business['imageUrl'] ?? widget.business['logoUrl'];
    final title = name is String && name.trim().isNotEmpty
        ? name.trim()
        : widget.plan.name;
    return _NavyMembershipCard(
      children: [
        Row(
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: SizedBox.square(
                dimension: 40,
                child: image is String && image.trim().isNotEmpty
                    ? Image.network(
                        image,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) =>
                            const _BusinessLogoFallback(),
                      )
                    : const _BusinessLogoFallback(),
              ),
            ),
            const SizedBox(width: 8),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Text(
                    'Annual membership',
                    style: TextStyle(color: Colors.white70, fontSize: 12),
                  ),
                  Text(
                    title,
                    style: text.titleMedium?.copyWith(
                      color: SubberryColors.paper,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
        const SizedBox(height: 10),
        const Text('Maximum discount', style: TextStyle(color: Colors.white70)),
        Text(
          '${MembershipRewards.maximumDiscount}% OFF',
          style: text.headlineMedium?.copyWith(
            color: SubberryColors.paper,
            fontWeight: FontWeight.w800,
          ),
        ),
        const Divider(height: 18, color: Colors.white24),
        const Row(
          children: [
            Expanded(child: Text('₹1 membership')),
            Text('12 months'),
          ],
        ),
      ],
    );
  }
}

class _PreviewRewardBenefit extends StatelessWidget {
  const _PreviewRewardBenefit({
    required this.label,
    required this.icon,
    required this.maximum,
  });

  final String label;
  final IconData icon;
  final double maximum;

  @override
  Widget build(BuildContext context) {
    final text = Theme.of(context).textTheme;
    return Container(
      padding: const EdgeInsets.all(10),
      decoration: BoxDecoration(
        color: SubberryColors.selection,
        borderRadius: BorderRadius.circular(10),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Icon(icon, color: SubberryColors.action, size: 17),
          const SizedBox(height: 5),
          Text(label, style: text.bodySmall),
          const SizedBox(height: 2),
          Text(_rewardPercent(maximum), style: text.titleMedium),
          Text('Maximum reward', style: text.bodySmall),
        ],
      ),
    );
  }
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

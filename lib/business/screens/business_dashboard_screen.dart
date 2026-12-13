import 'dart:async';

import 'package:cloud_firestore/cloud_firestore.dart';
import 'package:flutter/cupertino.dart' show CupertinoPageRoute;
import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../subberry_tab_navigation.dart';
import '../design/subberry_theme.dart';
import '../models/business_access.dart';
import '../models/business_management.dart';
import '../services/firestore_repository.dart';
import 'business_account_screen.dart';
import 'business_customers_screen.dart';
import 'business_module_components.dart';
import 'business_profile_screen.dart';
import 'business_subscriptions_screen.dart';

enum BusinessSection {
  overview('Overview', Icons.space_dashboard_outlined),
  customers('Customers', Icons.people_alt_outlined),
  membershipPlans('Plans', Icons.card_membership_outlined);

  const BusinessSection(this.label, this.icon);

  final String label;
  final IconData icon;
}

class BusinessDashboardScreen extends StatefulWidget {
  const BusinessDashboardScreen({
    super.key,
    required this.access,
    this.initialBusiness,
    required this.onSwitchToCustomer,
    required this.onSignOut,
    this.userName,
    this.userEmail,
    this.userPhoneNumber,
    this.onEditRegistration,
    this.setupStatus,
    this.verification,
    this.canPublish = false,
    this.onVerificationNotices,
    this.unreadVerificationNotices = 0,
    this.checkingWorkspace = false,
    required this.repository,
  });

  final BusinessAccess access;
  final Map<String, dynamic>? initialBusiness;
  final VoidCallback onSwitchToCustomer;
  final Future<void> Function() onSignOut;
  final String? userName;
  final String? userEmail;
  final String? userPhoneNumber;
  final Future<bool> Function()? onEditRegistration;
  final Widget? setupStatus;
  final Widget? verification;
  final bool canPublish;
  final VoidCallback? onVerificationNotices;
  final int unreadVerificationNotices;
  final bool checkingWorkspace;
  final FirestoreRepository repository;

  @override
  State<BusinessDashboardScreen> createState() =>
      _BusinessDashboardScreenState();
}

class _BusinessDashboardScreenState extends State<BusinessDashboardScreen> {
  final _sectionHistory = [BusinessSection.overview];
  BusinessSection get _selectedSection => _sectionHistory.last;
  bool get _hasAccess => widget.access.canAccessBusiness;
  String get _roleLabel =>
      _hasAccess ? widget.access.roleLabel : 'Business owner';

  @override
  void didUpdateWidget(covariant BusinessDashboardScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.access.canAccessBusiness && !_hasAccess) {
      _sectionHistory
        ..clear()
        ..add(BusinessSection.overview);
    }
  }

  void _selectSection(BusinessSection section) {
    if (_selectedSection == section) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(() {
      if (section == BusinessSection.overview) _sectionHistory.clear();
      _sectionHistory.add(section);
    });
  }

  void _backToPreviousSection() {
    if (_sectionHistory.length < 2) return;
    FocusManager.instance.primaryFocus?.unfocus();
    setState(_sectionHistory.removeLast);
  }

  void _openAccountProfile(BuildContext context) {
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (routeContext) => BusinessAccountScreen(
        name: widget.userName,
        email: widget.userEmail,
        phoneNumber: widget.userPhoneNumber,
        roleLabel: _roleLabel,
        businessId: widget.access.businessId,
        onSignOut: () async {
          await widget.onSignOut();
          if (routeContext.mounted &&
              ModalRoute.isCurrentOf(routeContext) == true) {
            Navigator.of(routeContext).pop();
          }
        },
      ),
    );
  }

  void _openBusinessProfile(BuildContext context, FirestoreDocument document) {
    final businessId = widget.access.businessId;
    if (businessId == null || businessId != document.id) return;
    final edit = widget.access.role == BusinessRole.owner
        ? widget.onEditRegistration
        : null;
    final theme = Theme.of(context);
    Navigator.of(context).push<void>(
      CupertinoPageRoute<void>(
        builder: (routeContext) => Theme(
          data: theme,
          child: BusinessProfileScreen(
            businessId: businessId,
            initialBusiness: document,
            repository: widget.repository,
            onEditDetails: edit == null
                ? null
                : () async {
                    final canViewProfile = await edit();
                    if (!canViewProfile &&
                        routeContext.mounted &&
                        ModalRoute.isCurrentOf(routeContext) == true) {
                      Navigator.of(routeContext).pop();
                    }
                  },
          ),
        ),
      ),
    );
  }

  bool get _canManageBusiness =>
      widget.access.role == BusinessRole.owner ||
      widget.access.role == BusinessRole.admin ||
      widget.access.role == BusinessRole.manager;

  static const _primarySections = [
    BusinessSection.overview,
    BusinessSection.customers,
    BusinessSection.membershipPlans,
  ];

  @override
  Widget build(BuildContext context) => Theme(
    data: businessTheme(Theme.of(context)),
    child: Builder(builder: _buildWorkspace),
  );

  Widget _buildWorkspace(BuildContext context) {
    final selectedIndex = _primarySections.indexOf(_selectedSection);
    final tabs = [
      SubberryNavigationTab(
        id: 'business-overview',
        label: BusinessSection.overview.label,
        icon: BusinessSection.overview.icon,
        page: _BusinessOverview(
          key: const ValueKey('business-overview'),
          businessId: widget.access.businessId,
          initialBusiness: widget.initialBusiness,
          onOpenBusinessProfile: (document) =>
              _openBusinessProfile(context, document),
          repository: widget.repository,
          setupStatus: widget.setupStatus,
          verification: widget.verification,
          checkingWorkspace: widget.checkingWorkspace,
        ),
      ),
      SubberryNavigationTab(
        id: 'business-customers',
        label: BusinessSection.customers.label,
        icon: BusinessSection.customers.icon,
        page: _hasAccess
            ? BusinessCustomersScreen(
                key: const ValueKey('business-customers'),
                businessId: widget.access.businessId,
                repository: widget.repository,
              )
            : _OverviewMessage(
                title: 'Customers',
                message: widget.checkingWorkspace
                    ? 'Checking business status…'
                    : 'Customer records and purchase history become available after business verification.',
              ),
      ),
      SubberryNavigationTab(
        id: 'business-plans',
        label: BusinessSection.membershipPlans.label,
        icon: BusinessSection.membershipPlans.icon,
        page: _hasAccess
            ? BusinessSubscriptionsScreen(
                key: const ValueKey('business-plans'),
                onSwitchToCustomer: widget.onSwitchToCustomer,
                businessId: widget.access.businessId,
                plansOnly: true,
                repository: widget.repository,
                canManage: _canManageBusiness,
                canPublish: widget.canPublish,
              )
            : _OverviewMessage(
                title: 'Membership plans',
                message: widget.checkingWorkspace
                    ? 'Checking business status…'
                    : 'You can create and manage membership plans after business verification.',
              ),
      ),
    ];
    return PopScope<Object?>(
      canPop: _selectedSection == BusinessSection.overview,
      onPopInvokedWithResult: (didPop, _) {
        if (!didPop) _backToPreviousSection();
      },
      child: Scaffold(
        body: SafeArea(
          bottom: false,
          child: Column(
            children: [
              BusinessWorkspaceHeader(
                onOpenProfile: () => _openAccountProfile(context),
                onVerificationNotices: widget.onVerificationNotices,
                unreadNotices: widget.unreadVerificationNotices,
              ),
              Expanded(
                child: SubberryTabNavigation(
                  tabs: tabs,
                  selectedIndex: selectedIndex,
                  onSelected: (index) =>
                      _selectSection(_primarySections[index]),
                  wrapLabels: true,
                  indicatorColor: SubberryColors.accent,
                  selectedColor: SubberryColors.ink,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _BusinessOverview extends StatefulWidget {
  const _BusinessOverview({
    super.key,
    required this.businessId,
    this.initialBusiness,
    required this.onOpenBusinessProfile,
    required this.repository,
    this.setupStatus,
    this.verification,
    required this.checkingWorkspace,
  });

  final String? businessId;
  final Map<String, dynamic>? initialBusiness;
  final ValueChanged<FirestoreDocument> onOpenBusinessProfile;
  final FirestoreRepository repository;
  final Widget? setupStatus;
  final Widget? verification;
  final bool checkingWorkspace;

  @override
  State<_BusinessOverview> createState() => _BusinessOverviewState();
}

class _BusinessOverviewState extends State<_BusinessOverview> {
  StreamSubscription<FirestoreDocument?>? _businessListener;
  StreamSubscription<List<FirestoreDocument>>? _subscriptionsListener;
  StreamSubscription<List<FirestoreDocument>>? _transactionsListener;
  StreamSubscription<List<FirestoreDocument>>? _customersListener;
  final Map<String, String> _errors = {};
  FirestoreDocument? _business;
  List<FirestoreDocument>? _subscriptions;
  List<FirestoreDocument>? _transactions;
  List<FirestoreDocument>? _customers;
  bool _profileLoaded = false;

  @override
  void initState() {
    super.initState();
    _watchData(notify: false);
  }

  @override
  void didUpdateWidget(covariant _BusinessOverview oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.businessId != widget.businessId ||
        oldWidget.repository != widget.repository) {
      _watchData(notify: false);
    }
  }

  @override
  void dispose() {
    unawaited(_businessListener?.cancel());
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_transactionsListener?.cancel());
    unawaited(_customersListener?.cancel());
    super.dispose();
  }

  void _retry() => _watchData();

  void _watchData({bool notify = true}) {
    unawaited(_businessListener?.cancel());
    unawaited(_subscriptionsListener?.cancel());
    unawaited(_transactionsListener?.cancel());
    unawaited(_customersListener?.cancel());

    final id = widget.businessId;
    final initialBusiness = widget.initialBusiness;
    _business =
        id != null && initialBusiness != null && initialBusiness.isNotEmpty
        ? FirestoreDocument(id: id, data: initialBusiness)
        : null;
    _subscriptions = null;
    _transactions = null;
    _customers = null;
    _errors.clear();
    _profileLoaded = false;
    if (notify && mounted) setState(() {});

    if (id == null || id.trim().isEmpty) return;

    final repository = widget.repository;
    _businessListener = repository
        .watchBusinessRecord(id)
        .listen(
          (record) => _receive('Business profile', () {
            _business = record;
            _profileLoaded = true;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Business profile', error, stackTrace),
        );
    _subscriptionsListener = repository
        .watchBusinessSubscriptions(id)
        .listen(
          (records) => _receive('Subscriptions', () {
            _subscriptions = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Subscriptions', error, stackTrace),
        );
    _transactionsListener = repository
        .watchBusinessTransactions(id)
        .listen(
          (records) => _receive('Transactions', () {
            _transactions = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Transactions', error, stackTrace),
        );
    _customersListener = repository
        .watchBusinessCustomers(id)
        .listen(
          (records) => _receive('Customers', () {
            _customers = records;
          }),
          onError: (Object error, StackTrace stackTrace) =>
              _fail('Customers', error, stackTrace),
        );
  }

  void _receive(String source, VoidCallback update) {
    if (!mounted) return;
    setState(() {
      update();
      _errors.remove(source);
    });
  }

  void _fail(String source, Object error, StackTrace stackTrace) {
    FlutterError.reportError(
      FlutterErrorDetails(
        exception: error,
        stack: stackTrace,
        library: 'Subberry business dashboard · $source',
      ),
    );
    if (!mounted) return;
    setState(() {
      _errors[source] = error is FirebaseException
          ? 'Firebase ${error.code}: ${error.message ?? 'No additional details.'}'
          : error.toString();
    });
  }

  @override
  Widget build(BuildContext context) {
    if (widget.businessId == null) {
      return _overviewFrame(
        children: [
          if (widget.checkingWorkspace) ...[
            const Text('Checking business status…'),
            const SizedBox(height: 8),
            const LoadingSpinner(label: 'Checking business status'),
          ] else if (widget.setupStatus != null)
            widget.setupStatus!,
        ],
      );
    }
    return _buildDashboard(
      _BusinessOverviewData(
        business: _business,
        subscriptions: _subscriptions,
        transactions: _transactions,
        customers: _customers,
        errors: Map.unmodifiable(_errors),
      ),
    );
  }

  Widget _buildDashboard(_BusinessOverviewData data) {
    String metricPlaceholder(String source) =>
        data.errors.containsKey(source) ? 'Unavailable' : '—';

    final rawSubscriptions = data.subscriptions ?? const <FirestoreDocument>[];
    final rawTransactions = data.transactions ?? const <FirestoreDocument>[];
    final rawCustomers = data.customers ?? const <FirestoreDocument>[];
    final subscriptions = rawSubscriptions
        .map(
          (document) => BusinessSubscription.fromFirestore(
            id: document.id,
            data: document.data,
          ),
        )
        .toList();
    final transactions = rawTransactions
        .map(
          (document) => BusinessTransaction.fromFirestore(
            id: document.id,
            data: document.data,
          ),
        )
        .toList();
    final revenueTransactions = transactions
        .where(
          (transaction) =>
              transaction.status == TransactionStatus.successful ||
              transaction.status == TransactionStatus.partiallyRefunded ||
              transaction.status == TransactionStatus.refunded,
        )
        .toList();
    final successfulTransactions = transactions
        .where(
          (transaction) => transaction.status == TransactionStatus.successful,
        )
        .toList();
    final revenue = revenueTransactions.fold<int>(
      0,
      (total, transaction) => total + transaction.netRevenue,
    );
    final discounts = successfulTransactions.fold<int>(
      0,
      (total, transaction) => total + transaction.discount,
    );
    final now = DateTime.now();
    final todayStart = DateTime(now.year, now.month, now.day);
    final tomorrow = DateTime(now.year, now.month, now.day + 1);
    final todayRevenue = transactions.fold<int>(
      0,
      (total, transaction) =>
          total + transaction.revenueDuring(todayStart, tomorrow),
    );
    final monthStart = DateTime(now.year, now.month);
    final monthRevenue = transactions.fold<int>(
      0,
      (total, transaction) =>
          total + transaction.revenueDuring(monthStart, tomorrow),
    );
    final recentStart = now.subtract(const Duration(days: 30));
    final newSubscriberIds = rawSubscriptions
        .where((document) {
          final date = _overviewDate(
            document.data['startedAt'] ?? document.data['createdAt'],
          );
          return date != null &&
              !date.isBefore(recentStart) &&
              _isConfirmedSubscription(document.data) &&
              document.data['isRenewal'] != true &&
              document.data['type'] != 'renewal';
        })
        .map(_membershipCustomerId)
        .toSet();
    final newSubscribers = newSubscriberIds.length;
    final renewals = rawSubscriptions.where((document) {
      final value = document.data;
      final subscriptionStatus = _normalizedStatus(
        value['subscriptionStatus'] ?? value['status'],
      );
      final paymentStatus = _normalizedStatus(value['paymentStatus']);
      final confirmed =
          paymentStatus == 'success' ||
          paymentStatus == 'successful' ||
          paymentStatus == 'captured' ||
          paymentStatus == 'paid' ||
          subscriptionStatus == 'active';
      return confirmed &&
          (value['isRenewal'] == true || value['type'] == 'renewal');
    }).length;
    final cancelledRecently = rawSubscriptions.where((document) {
      final date = _overviewDate(
        document.data['cancelledAt'] ?? document.data['cancellationDate'],
      );
      return _normalizedStatus(
                document.data['subscriptionStatus'] ?? document.data['status'],
              ) ==
              'cancelled' &&
          date != null &&
          !date.isBefore(recentStart);
    }).length;
    final activeSubscriptions = rawSubscriptions
        .where((document) => _isCurrentlyActiveSubscription(document, now))
        .toList();
    final activeMemberCount = activeSubscriptions
        .map(_membershipCustomerId)
        .toSet()
        .length;
    final expiringSoon = activeSubscriptions.where((document) {
      final expiry = _subscriptionExpiry(document.data);
      return expiry != null &&
          !expiry.isBefore(now) &&
          expiry.isBefore(now.add(const Duration(days: 30)));
    }).length;
    final averageBill = successfulTransactions.isEmpty
        ? null
        : (successfulTransactions.fold<int>(
                    0,
                    (total, transaction) => total + transaction.billAmount,
                  ) /
                  successfulTransactions.length)
              .round();
    final discountTransactions = successfulTransactions
        .where((transaction) => transaction.discount > 0)
        .length;
    final planDistribution = <String, int>{};
    for (final document in rawSubscriptions) {
      final plan = (document.data['planName'] ?? document.data['planId'])
          ?.toString()
          .trim();
      if (plan != null && plan.isNotEmpty) {
        planDistribution.update(
          plan,
          (amount) => amount + 1,
          ifAbsent: () => 1,
        );
      }
    }
    final membershipStatusCounts = {
      'Active': activeSubscriptions.length,
      'Expired': subscriptions
          .where((item) => item.status == SubscriptionStatus.expired)
          .length,
      'Cancelled': subscriptions
          .where((item) => item.status == SubscriptionStatus.cancelled)
          .length,
      'Pending': subscriptions
          .where((item) => item.status == SubscriptionStatus.pending)
          .length,
    };

    final hasTransactions = data.transactions != null;
    final hasSubscriptions = data.subscriptions != null;
    final transactionPlaceholder = metricPlaceholder('Transactions');
    final subscriptionPlaceholder = metricPlaceholder('Subscriptions');
    final metrics = [
      _MetricData(
        'Total revenue',
        hasTransactions
            ? formatBusinessCurrency(revenue)
            : transactionPlaceholder,
        loading: !hasTransactions && !data.errors.containsKey('Transactions'),
      ),
      _MetricData(
        'Revenue today',
        hasTransactions
            ? formatBusinessCurrency(todayRevenue)
            : transactionPlaceholder,
        loading: !hasTransactions && !data.errors.containsKey('Transactions'),
      ),
      _MetricData(
        'Revenue this month',
        hasTransactions
            ? formatBusinessCurrency(monthRevenue)
            : transactionPlaceholder,
        loading: !hasTransactions && !data.errors.containsKey('Transactions'),
      ),
      _MetricData(
        'Active members',
        hasSubscriptions ? '$activeMemberCount' : subscriptionPlaceholder,
        loading: !hasSubscriptions && !data.errors.containsKey('Subscriptions'),
      ),
    ];

    return _overviewFrame(
      children: [
        if (data.business case final business?)
          _BusinessIdentityCard(
            document: business,
            onTap: () => widget.onOpenBusinessProfile(business),
          )
        else if (!_profileLoaded &&
            !data.errors.containsKey('Business profile'))
          const SkeletonRows(
            label: 'Loading business profile',
            count: 1,
            leadingSize: 44,
          ),
        if (widget.verification != null) ...[
          const SizedBox(height: 12),
          widget.verification!,
        ],
        if (data.errors.isNotEmpty) ...[
          const SizedBox(height: 12),
          _BusinessDataWarning(errors: data.errors, onRetry: _retry),
        ] else if (data.business == null && _profileLoaded) ...[
          const SizedBox(height: 12),
          _BusinessDataWarning(
            errors: const {
              'Business profile':
                  'The approved business profile could not be loaded.',
            },
            onRetry: _retry,
          ),
        ],

        const SizedBox(height: 22),
        const BusinessSectionHeading(title: 'Key metrics'),
        const SizedBox(height: 10),
        _MetricGrid(metrics: metrics),
        const SizedBox(height: 22),
        const BusinessSectionHeading(title: 'Breakdowns'),
        const SizedBox(height: 10),
        _AnalyticsSummary(
          title: 'Revenue analytics',
          children: [
            BusinessDetailRow(
              'Total transactions',
              hasTransactions
                  ? '${transactions.length}'
                  : transactionPlaceholder,
            ),
            BusinessDetailRow(
              'Successful transactions',
              hasTransactions
                  ? '${successfulTransactions.length}'
                  : transactionPlaceholder,
            ),
            BusinessDetailRow(
              'Discounts given',
              hasTransactions
                  ? formatBusinessCurrency(discounts)
                  : transactionPlaceholder,
            ),
            BusinessDetailRow(
              'Discount redemptions',
              hasTransactions
                  ? '$discountTransactions'
                  : transactionPlaceholder,
            ),
            BusinessDetailRow(
              'Average bill value',
              hasTransactions
                  ? formatBusinessCurrency(averageBill ?? 0)
                  : transactionPlaceholder,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _AnalyticsSummary(
          title: 'Membership growth',
          children: [
            BusinessDetailRow(
              'Total customers',
              data.customers == null
                  ? metricPlaceholder('Customers')
                  : '${rawCustomers.length}',
            ),
            BusinessDetailRow(
              'New subscribers · 30 days',
              hasSubscriptions ? '$newSubscribers' : subscriptionPlaceholder,
            ),
            BusinessDetailRow(
              'Membership renewals',
              hasSubscriptions ? '$renewals' : subscriptionPlaceholder,
            ),
            BusinessDetailRow(
              'Cancelled · 30 days',
              hasSubscriptions ? '$cancelledRecently' : subscriptionPlaceholder,
            ),
          ],
        ),
        const SizedBox(height: 8),
        _AnalyticsSummary(
          title: 'Membership performance',
          children: [
            for (final entry in membershipStatusCounts.entries)
              BusinessDetailRow(
                entry.key,
                hasSubscriptions ? '${entry.value}' : subscriptionPlaceholder,
              ),
            BusinessDetailRow(
              'Expiring · 30 days',
              hasSubscriptions ? '$expiringSoon' : subscriptionPlaceholder,
            ),
            if (hasSubscriptions) ...[
              if (planDistribution.isEmpty)
                const BusinessDetailRow('Plans', 'No plan records')
              else
                for (final entry in planDistribution.entries)
                  BusinessDetailRow(entry.key, '${entry.value}'),
            ],
          ],
        ),
      ],
    );
  }

  Widget _overviewFrame({required List<Widget> children}) => BusinessPageBody(
    scrollKey: PageStorageKey<String>(
      widget.businessId == null
          ? 'business-setup-scroll'
          : 'business-overview-scroll',
    ),
    children: [
      const BusinessPageHeader(title: 'Business overview'),
      const SizedBox(height: 14),
      ...children,
    ],
  );
}

class _BusinessOverviewData {
  const _BusinessOverviewData({
    required this.business,
    required this.subscriptions,
    required this.transactions,
    required this.customers,
    this.errors = const {},
  });

  final FirestoreDocument? business;
  final List<FirestoreDocument>? subscriptions;
  final List<FirestoreDocument>? transactions;
  final List<FirestoreDocument>? customers;
  final Map<String, String> errors;
}

class _BusinessIdentityCard extends StatelessWidget {
  const _BusinessIdentityCard({required this.document, required this.onTap});

  final FirestoreDocument document;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final data = document.data;

    final name = data['name']?.toString().trim() ?? '';
    final imageUrl = data['imageUrl']?.toString().trim() ?? '';
    final summary = [data['category'], data['address']]
        .whereType<String>()
        .map((value) => value.trim())
        .where((value) => value.isNotEmpty)
        .join(' · ');
    const fallback = ColoredBox(
      color: SubberryColors.selection,
      child: Icon(
        Icons.storefront_outlined,
        color: SubberryColors.ink,
        size: 22,
      ),
    );

    return DecoratedBox(
      decoration: SubberryStyles.card,
      child: Material(
        color: Colors.transparent,
        shape: SubberryStyles.cardShape,
        child: InkWell(
          onTap: onTap,
          borderRadius: SubberryStyles.cardBorder,
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Row(
              children: [
                ClipRRect(
                  borderRadius: BorderRadius.circular(12),
                  child: SizedBox.square(
                    dimension: 44,
                    child: imageUrl.isEmpty
                        ? fallback
                        : Image.network(
                            imageUrl,
                            cacheWidth:
                                (44 * MediaQuery.devicePixelRatioOf(context))
                                    .ceil(),
                            fit: BoxFit.cover,
                            frameBuilder: (_, child, frame, cached) =>
                                frame == null && !cached ? fallback : child,
                            errorBuilder: (_, _, _) => fallback,
                          ),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        name.isEmpty ? 'Business name not provided' : name,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      if (summary.isNotEmpty)
                        Text(
                          summary,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: SubberryColors.muted,
                            fontSize: 13,
                          ),
                        ),
                    ],
                  ),
                ),
                const SizedBox(width: 8),
                const BusinessStatusBadge(label: 'Approved'),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _BusinessDataWarning extends StatelessWidget {
  const _BusinessDataWarning({required this.errors, required this.onRetry});

  final Map<String, String> errors;
  final VoidCallback onRetry;

  @override
  Widget build(BuildContext context) => Container(
    padding: const EdgeInsets.all(14),
    decoration: BoxDecoration(
      color: SubberryColors.paper,
      borderRadius: BorderRadius.circular(18),
      border: Border.all(color: SubberryColors.line),
    ),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Some business data could not be loaded',
          style: Theme.of(context).textTheme.titleMedium,
        ),
        const SizedBox(height: 8),
        for (final entry in errors.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              '${entry.key}: ${entry.value}',
              style: const TextStyle(
                color: SubberryColors.muted,
                fontSize: 11,
                height: 1.4,
              ),
            ),
          ),
        Align(
          alignment: Alignment.centerRight,
          child: TextButton.icon(
            onPressed: onRetry,
            icon: const Icon(Icons.refresh_rounded),
            label: const Text('Retry'),
          ),
        ),
      ],
    ),
  );
}

DateTime? _overviewDate(Object? value) => switch (value) {
  Timestamp timestamp => timestamp.toDate(),
  DateTime date => date,
  String string => DateTime.tryParse(string),
  _ => null,
};

String _normalizedStatus(Object? value) => (value ?? '')
    .toString()
    .trim()
    .toLowerCase()
    .replaceAll('-', '_')
    .replaceAll(' ', '_');

DateTime? _subscriptionExpiry(Map<String, dynamic> data) => _overviewDate(
  data['expiresAt'] ??
      data['expiryDate'] ??
      data['renewalAt'] ??
      data['renewalDate'],
);

bool _isCurrentlyActiveSubscription(FirestoreDocument document, DateTime now) {
  final status = _normalizedStatus(
    document.data['subscriptionStatus'] ?? document.data['status'],
  );
  final paymentStatus = _normalizedStatus(document.data['paymentStatus']);
  final refundStatus = _normalizedStatus(document.data['refundStatus']);
  if (status != 'active' ||
      paymentStatus == 'refunded' ||
      paymentStatus == 'partially_refunded' ||
      document.data['refunded'] == true ||
      refundStatus == 'refunded' ||
      refundStatus == 'complete' ||
      refundStatus == 'completed') {
    return false;
  }
  final expiry = _subscriptionExpiry(document.data);
  return expiry == null || expiry.isAfter(now);
}

bool _isConfirmedSubscription(Map<String, dynamic> data) {
  final paymentStatus = _normalizedStatus(data['paymentStatus']);
  if (const {
    'success',
    'successful',
    'captured',
    'paid',
    'succeeded',
  }.contains(paymentStatus)) {
    return true;
  }
  return const {
    'active',
    'past_due',
    'expired',
    'cancelled',
  }.contains(_normalizedStatus(data['subscriptionStatus'] ?? data['status']));
}

String _membershipCustomerId(FirestoreDocument document) {
  final customerId =
      document.data['customerId'] ??
      document.data['customerUid'] ??
      document.data['uid'];
  if (customerId is String && customerId.trim().isNotEmpty) {
    return customerId.trim();
  }
  return document.id;
}

class _OverviewMessage extends StatelessWidget {
  const _OverviewMessage({required this.title, required this.message});

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) => BusinessPageBody(
    children: [
      BusinessPageHeader(title: title),
      const SizedBox(height: 14),
      BusinessEmptyState(title: 'Available after approval', message: message),
    ],
  );
}

class _MetricData {
  const _MetricData(this.label, this.value, {this.loading = false});

  final bool loading;

  final String label;
  final String value;
}

class _MetricGrid extends StatelessWidget {
  const _MetricGrid({required this.metrics});

  final List<_MetricData> metrics;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 12.0;
      final minWidth = 135 * MediaQuery.textScalerOf(context).scale(1);
      final columns = constraints.maxWidth >= 2 * minWidth + gap ? 2 : 1;
      final width = (constraints.maxWidth - (columns - 1) * gap) / columns;
      return Wrap(
        spacing: gap,
        runSpacing: gap,
        children: [
          for (final metric in metrics)
            SizedBox(
              width: width,
              child: _MetricCard(metric: metric),
            ),
        ],
      );
    },
  );
}

class _MetricCard extends StatelessWidget {
  const _MetricCard({required this.metric});

  final _MetricData metric;

  @override
  Widget build(BuildContext context) => Container(
    constraints: const BoxConstraints(minHeight: 82),
    padding: const EdgeInsets.all(14),
    decoration: SubberryStyles.card,
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (metric.loading)
          LoadingSkeleton(
            label: 'Loading ${metric.label.toLowerCase()}',
            child: const SkeletonBlock(width: 64, height: 22),
          )
        else
          Text(metric.value, style: Theme.of(context).textTheme.titleLarge),
        const SizedBox(height: 4),
        Text(
          metric.label,
          style: const TextStyle(color: SubberryColors.muted, fontSize: 12),
        ),
      ],
    ),
  );
}

class _AnalyticsSummary extends StatelessWidget {
  const _AnalyticsSummary({required this.title, required this.children});

  final String title;
  final List<BusinessDetailRow> children;

  @override
  Widget build(BuildContext context) => Card(
    clipBehavior: Clip.antiAlias,
    child: ExpansionTile(
      key: PageStorageKey<String>(title),
      shape: const Border(),
      collapsedShape: const Border(),
      title: Text(title, style: Theme.of(context).textTheme.titleMedium),
      childrenPadding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
      children: [
        for (final row in children) ...[const Divider(height: 1), row],
      ],
    ),
  );
}

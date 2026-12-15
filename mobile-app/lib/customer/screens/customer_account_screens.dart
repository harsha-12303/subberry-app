import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../loading_ui.dart';
import '../../accounts.dart';
import '../customer_view_model.dart';
import '../models/customer_membership.dart';
import 'customer_components.dart';
import 'customer_membership_screens.dart';
import 'customer_profile_editor.dart';
export 'customer_subscriptions_wallet.dart' show CustomerSubscriptionsScreen;

enum _TransactionFilter {
  membership(
    'Membership Transactions',
    Icons.card_membership_outlined,
    'No membership purchases',
    'Your paid memberships will appear here.',
  ),
  payBill(
    'Pay Bill Transactions',
    Icons.receipt_long_outlined,
    'No bill payments',
    'Your paid bills will appear here.',
  );

  const _TransactionFilter(
    this.label,
    this.icon,
    this.emptyTitle,
    this.emptyDetail,
  );

  final String label;
  final IconData icon;
  final String emptyTitle, emptyDetail;
}

class CustomerTransactionsScreen extends StatefulWidget {
  const CustomerTransactionsScreen({super.key, required this.model});

  final CustomerViewModel model;

  @override
  State<CustomerTransactionsScreen> createState() =>
      _CustomerTransactionsScreenState();
}

class _CustomerTransactionsScreenState
    extends State<CustomerTransactionsScreen> {
  static const _storage = FlutterSecureStorage();
  _TransactionFilter? _selected;
  Future<void> _pendingWrite = Future.value();
  String get _preferenceKey =>
      'customer_transaction_filter_${widget.model.uid}';
  late Stream<List<CustomerBillPayment>> _billPayments = widget.model.repository
      .watchBillPayments(widget.model.uid);

  @override
  void initState() {
    super.initState();
    unawaited(_restoreFilter());
  }

  Future<void> _restoreFilter() async {
    try {
      final saved = await _storage.read(key: _preferenceKey);
      if (!mounted || _selected != null) return;
      setState(() {
        _selected = saved == _TransactionFilter.payBill.name
            ? _TransactionFilter.payBill
            : _TransactionFilter.membership;
      });
    } catch (_) {
      // The default filter is available if device storage fails.
    }
  }

  void _selectFilter(_TransactionFilter filter) {
    if (filter == _selected) return;
    setState(() => _selected = filter);
    final key = _preferenceKey;
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await _storage.write(key: key, value: filter.name);
      } catch (_) {
        // The filter still applies for this session if device storage fails.
      }
    });
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) => StreamBuilder<List<CustomerBillPayment>>(
      stream: _billPayments,
      builder: (context, snapshot) {
        final model = widget.model;
        final filter = _selected ?? _TransactionFilter.membership;
        final showBills = filter == _TransactionFilter.payBill;
        final payments =
            <
                ({
                  String title,
                  String business,
                  DateTime? date,
                  int amount,
                  int refunded,
                })
              >[
                if (!showBills)
                  for (final membership in model.membershipPurchases)
                    (
                      title: membership.plan.name,
                      business: membership.businessName,
                      date: membership.start,
                      amount: membership.paidAmountPaise,
                      refunded: membership.refundedAmountPaise,
                    )
                else
                  for (final bill
                      in snapshot.data ?? const <CustomerBillPayment>[])
                    (
                      title: 'Bill payment',
                      business: bill.businessName,
                      date: bill.paidAt,
                      amount: bill.amountPaise,
                      refunded: bill.refundedAmountPaise,
                    ),
              ]
              ..sort(
                (a, b) => (b.date?.millisecondsSinceEpoch ?? 0).compareTo(
                  a.date?.millisecondsSinceEpoch ?? 0,
                ),
              );
        final loading = showBills
            ? snapshot.connectionState == ConnectionState.waiting
            : model.loadingMemberships;
        final billError = showBills && snapshot.hasError;
        return CustomerPageBody(
          children: [
            const CustomerHeader('Transactions'),
            const SizedBox(height: 12),
            CustomerSegments(
              options: [
                for (final option in _TransactionFilter.values)
                  (option, option.label),
              ],
              selected: filter,
              onSelected: _selectFilter,
            ),
            const SizedBox(height: 10),
            if (billError)
              CustomerMessage(
                icon: Icons.error_outline,
                title: 'Couldn’t load bill payments',
                actionLabel: 'Try again',
                onAction: () => setState(
                  () => _billPayments = model.repository.watchBillPayments(
                    model.uid,
                  ),
                ),
              ),
            if (loading && payments.isEmpty)
              const SkeletonRows(
                label: 'Loading transactions',
                leadingSize: 32,
              ),
            if (payments.isEmpty && !loading && !billError)
              AnimatedSwitcher(
                duration: const Duration(milliseconds: 180),
                child: CustomerMessage(
                  key: ValueKey(filter),
                  icon: filter.icon,
                  title: filter.emptyTitle,
                  detail: filter.emptyDetail,
                ),
              ),
            for (final payment in payments)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: CustomerCard(
                  child: ListTile(
                    contentPadding: EdgeInsets.zero,
                    leading: const Icon(Icons.receipt_long_outlined),
                    title: Text(payment.title),
                    subtitle: Text(
                      [
                        payment.business,
                        if (payment.date != null)
                          dateLabel(context, payment.date),
                        if (payment.refunded > 0)
                          '${moneyLabel(payment.refunded)} refunded',
                      ].join(' · '),
                    ),
                    trailing: Text(moneyLabel(payment.amount)),
                  ),
                ),
              ),
          ],
        );
      },
    ),
  );
}

class CustomerNotificationsScreen extends StatefulWidget {
  const CustomerNotificationsScreen({
    super.key,
    required this.model,
    this.asSheet = false,
    this.onSupportTicket,
  });
  final CustomerViewModel model;
  final bool asSheet;
  final Future<void> Function(String)? onSupportTicket;

  @override
  State<CustomerNotificationsScreen> createState() =>
      _CustomerNotificationsScreenState();
}

class _CustomerNotificationsScreenState
    extends State<CustomerNotificationsScreen> {
  Future<void> _open(CustomerNotice notice) async {
    try {
      if (!notice.read) await widget.model.markRead(notice.id);
      if (!mounted) return;
      if (notice.ticketId.isNotEmpty) {
        await widget.onSupportTicket?.call(notice.ticketId);
        return;
      }
      final membershipId = notice.membershipId;
      if (membershipId.isEmpty) return;
      final record = await widget.model.loadMembership(membershipId);
      if (!mounted) return;
      await Navigator.push(
        context,
        customerRoute(
          context,
          ActiveMembershipScreen(model: widget.model, membership: record),
        ),
      );
    } catch (error) {
      if (mounted) {
        ScaffoldMessenger.of(context)
            .showSnackBar(SnackBar(content: Text(accountError(error))));
      }
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final notices = model.visibleNotifications;
      final waitingForMemberships =
          !model.testMode &&
          model.loadingMemberships &&
          model.notifications.any((notice) => notice.membershipId.isNotEmpty);
      final children = <Widget>[
        if (model.loadingNotifications || waitingForMemberships) ...[
          if (notices.isEmpty)
            const SkeletonRows(
              label: 'Loading notifications',
              leadingSize: 34,
              lines: 3,
            ),
        ] else if (model.notificationError != null)
          CustomerMessage(
            icon: Icons.cloud_off_outlined,
            title: 'Could not load notifications',
            detail: 'We couldn’t open your notifications right now.',
            actionLabel: 'Try again',
            onAction: model.watchNotifications,
          )
        else if (notices.isEmpty)
          const CustomerMessage(
            icon: Icons.notifications_none_rounded,
            title: 'You’re all caught up',
            detail: 'Membership updates and account notices will appear here.',
          ),
        for (final notice in notices)
          Padding(
            padding: const EdgeInsets.only(bottom: 9),
            child: CustomerCard(
              color: notice.read ? Colors.white : customerTint,
              onTap: () => _open(notice),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  CustomerIconTile(switch (notice.type) {
                    'supportReply' => Icons.forum_outlined,
                    'membership_activation' => Icons.task_alt_rounded,
                    'membership_expiry' => Icons.event_outlined,
                    'business_update' => Icons.storefront_outlined,
                    _ => Icons.notifications_outlined,
                  }, size: 34),
                  const SizedBox(width: 11),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          notice.title,
                          style: TextStyle(
                            fontWeight: notice.read
                                ? FontWeight.w500
                                : FontWeight.w700,
                          ),
                        ),
                        if (notice.body.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            notice.body,
                            style: const TextStyle(color: customerMuted),
                          ),
                        ],
                        const SizedBox(height: 4),
                        Text(
                          dateLabel(context, notice.visibleAt),
                          style: const TextStyle(
                            color: customerMuted,
                            fontSize: 11,
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (!notice.read)
                    const Padding(
                      padding: EdgeInsets.only(left: 7, top: 6),
                      child: Icon(
                        Icons.circle,
                        size: 8,
                        color: customerAction,
                        semanticLabel: 'Unread',
                      ),
                    ),
                ],
              ),
            ),
          ),
      ];
      if (widget.asSheet) {
        return CustomerSheet(title: 'Notifications', children: children);
      }
      return Scaffold(
        appBar: AppBar(title: const Text('Notifications')),
        body: SafeArea(child: CustomerPageBody(children: children)),
      );
    },
  );
}

class CustomerProfileScreen extends StatefulWidget {
  const CustomerProfileScreen({
    super.key,
    required this.model,
    required this.photo,
    required this.onLogout,
    required this.onNotifications,
    this.onSupport,
  });
  final CustomerViewModel model;
  final String photo;
  final Future<void> Function() onLogout;
  final VoidCallback onNotifications;
  final VoidCallback? onSupport;

  @override
  State<CustomerProfileScreen> createState() => _CustomerProfileScreenState();
}

class _CustomerProfileScreenState extends State<CustomerProfileScreen> {
  bool _loggingOut = false;

  Future<void> _external(String title, String value) async {
    final uri = Uri.tryParse(value.trim());
    if (uri != null && uri.scheme == 'https' && uri.host.isNotEmpty) {
      try {
        if (await launchUrl(uri, mode: LaunchMode.externalApplication)) return;
      } catch (_) {
        /* Keep unavailable links on the profile. */
      }
    }
    if (mounted) _message('$title is unavailable right now.');
  }

  void _message(String message) =>
      ScaffoldMessenger.of(context)
          .showSnackBar(SnackBar(content: Text(message)));

  Future<void> _logout() async {
    if (_loggingOut) return;
    setState(() => _loggingOut = true);
    try {
      await widget.onLogout();
    } catch (error) {
      if (mounted) _message(accountError(error));
    } finally {
      if (mounted) setState(() => _loggingOut = false);
    }
  }

  @override
  Widget build(BuildContext context) => CustomerPageBody(
    children: [
      const CustomerHeader('Profile'),
      const SizedBox(height: 14),
      CustomerCard(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                CustomerAvatar(
                  url: widget.photo,
                  size: 50,
                  icon: Icons.person_outline_rounded,
                  initials: widget.model.profile.name
                      .trim()
                      .split(RegExp(r'\s+'))
                      .where((word) => word.isNotEmpty)
                      .take(2)
                      .map((word) => word.characters.first.toUpperCase())
                      .join(),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: Text(
                    widget.model.profile.name.isEmpty
                        ? 'Customer'
                        : widget.model.profile.name,
                    style: Theme.of(context).textTheme.titleMedium
                        ?.copyWith(fontWeight: FontWeight.w800),
                  ),
                ),
                IconButton(
                  tooltip: 'Edit Profile',
                  onPressed: () => editCustomerProfile(context, widget.model),
                  style: IconButton.styleFrom(
                    foregroundColor: customerAction,
                    backgroundColor: customerTint,
                  ),
                  icon: const Icon(Icons.edit_outlined, size: 18),
                ),
              ],
            ),
            const SizedBox(height: 12),
            const Divider(height: 1, color: customerLine),
            const SizedBox(height: 11),
            _ProfileContact(
              icon: Icons.mail_outline_rounded,
              label: 'Email',
              value: widget.model.profile.email.isEmpty
                  ? 'Not on file'
                  : widget.model.profile.email,
            ),
            const SizedBox(height: 11),
            _ProfileContact(
              icon: Icons.phone_outlined,
              label: 'Mobile number',
              value: widget.model.profile.mobile.isEmpty
                  ? 'Not on file'
                  : widget.model.profile.mobile,
            ),
            const SizedBox(height: 11),
            _ProfileContact(
              icon: Icons.location_on_outlined,
              label: 'Location',
              value: widget.model.profile.location.isEmpty
                  ? 'Not on file'
                  : widget.model.profile.location,
            ),
          ],
        ),
      ),
      const SizedBox(height: 13),
      CustomerCard(
        padding: EdgeInsets.zero,
        child: Column(
          children: [
            _ProfileAction(
              icon: Icons.notifications_none_rounded,
              title: 'Notifications',
              onTap: widget.onNotifications,
            ),
            _ProfileAction(
              icon: Icons.help_outline_rounded,
              title: 'Help & Support',
              onTap:
                  widget.onSupport ??
                  () => _external(
                    'Help & Support',
                    const String.fromEnvironment('SUBBERRY_SUPPORT_URL'),
                  ),
            ),
            _ProfileAction(
              icon: Icons.description_outlined,
              title: 'Terms & Conditions',
              onTap: () => _external(
                'Terms & Conditions',
                const String.fromEnvironment('SUBBERRY_TERMS_URL'),
              ),
            ),
            _ProfileAction(
              icon: Icons.privacy_tip_outlined,
              title: 'Privacy Policy',
              last: true,
              onTap: () => _external(
                'Privacy Policy',
                const String.fromEnvironment('SUBBERRY_PRIVACY_URL'),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(height: 13),
      OutlinedButton.icon(
        onPressed: _loggingOut ? null : _logout,
        icon: const Icon(Icons.logout_rounded),
        label: Text(_loggingOut ? 'Signing out…' : 'Logout'),
      ),
    ],
  );
}

class _ProfileContact extends StatelessWidget {
  const _ProfileContact({
    required this.icon,
    required this.label,
    required this.value,
  });
  final IconData icon;
  final String label, value;

  @override
  Widget build(BuildContext context) => Row(
    crossAxisAlignment: CrossAxisAlignment.start,
    children: [
      Padding(
        padding: const EdgeInsets.only(top: 2),
        child: Icon(icon, color: customerAction, size: 17),
      ),
      const SizedBox(width: 9),
      Expanded(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: Theme.of(context).textTheme.labelSmall
                  ?.copyWith(color: customerMuted),
            ),
            const SizedBox(height: 2),
            Text(
              value,
              style: Theme.of(context).textTheme.bodyMedium
                  ?.copyWith(fontWeight: FontWeight.w600),
            ),
          ],
        ),
      ),
    ],
  );
}

class _ProfileAction extends StatelessWidget {
  const _ProfileAction({
    required this.icon,
    required this.title,
    required this.onTap,
    this.last = false,
  });
  final IconData icon;
  final String title;
  final VoidCallback onTap;
  final bool last;

  @override
  Widget build(BuildContext context) => Column(
    children: [
      ListTile(
        contentPadding: const EdgeInsets.symmetric(horizontal: 12),
        leading: CustomerIconTile(icon, size: 32),
        horizontalTitleGap: 10,
        minTileHeight: 51,
        title: Text(
          title,
          style: Theme.of(context).textTheme.bodyMedium
              ?.copyWith(fontWeight: FontWeight.w600),
        ),
        trailing: const Icon(
          Icons.chevron_right_rounded,
          size: 19,
          color: customerAction,
        ),
        onTap: onTap,
      ),
      if (!last)
        const Divider(
          height: 1,
          indent: 53,
          endIndent: 12,
          color: customerLine,
        ),
    ],
  );
}

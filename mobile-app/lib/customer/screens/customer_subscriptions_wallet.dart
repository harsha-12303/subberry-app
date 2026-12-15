import 'dart:async';
import 'dart:convert';

import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import '../../loading_ui.dart';
import '../customer_view_model.dart';
import '../models/customer_membership.dart';
import 'customer_components.dart';
import 'customer_membership_screens.dart';
import 'customer_wallet_card.dart';

enum _StatusFilter {
  active('Active'),
  expired('Expired');

  const _StatusFilter(this.label);
  final String label;
}

abstract interface class WalletPreferenceStore {
  Future<String?> read(String key);
  Future<void> write(String key, String value);
}

class _SecureWalletPreferenceStore implements WalletPreferenceStore {
  const _SecureWalletPreferenceStore();
  static const _storage = FlutterSecureStorage();
  @override
  Future<String?> read(String key) => _storage.read(key: key);
  @override
  Future<void> write(String key, String value) =>
      _storage.write(key: key, value: value);
}

class CustomerSubscriptionsScreen extends StatefulWidget {
  const CustomerSubscriptionsScreen({
    super.key,
    required this.model,
    required this.onExplore,
    this.preferenceStore = const _SecureWalletPreferenceStore(),
  });
  final CustomerViewModel model;
  final VoidCallback onExplore;
  final WalletPreferenceStore preferenceStore;
  @override
  State<CustomerSubscriptionsScreen> createState() =>
      _CustomerSubscriptionsScreenState();
}

class _CustomerSubscriptionsScreenState
    extends State<CustomerSubscriptionsScreen> {
  final Set<String> _favorites = {};
  _StatusFilter? _status;
  bool _changedPreferences = false;
  String _query = '';
  Future<void> _pendingWrite = Future.value();
  String get _preferenceKey => 'membership_wallet_v1_${widget.model.uid}';

  @override
  void initState() {
    super.initState();
    unawaited(_loadPreferences());
  }

  @override
  void didUpdateWidget(covariant CustomerSubscriptionsScreen oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.model.uid != widget.model.uid) {
      _favorites.clear();
      _status = null;
      _query = '';
      _changedPreferences = false;
      unawaited(_loadPreferences());
    }
  }

  Future<void> _loadPreferences() async {
    final key = _preferenceKey;
    try {
      final saved = await widget.preferenceStore.read(key);
      if (!mounted ||
          key != _preferenceKey ||
          _changedPreferences ||
          saved == null) {
        return;
      }
      final value = jsonDecode(saved);
      if (value is! Map) return;
      setState(() {
        _favorites.addAll(
          (value['favorites'] is List ? value['favorites'] as List : const [])
              .whereType<String>(),
        );
      });
    } catch (_) {
      // Preferences are optional; the wallet remains usable if storage fails.
    }
  }

  void _savePreferences() {
    _changedPreferences = true;
    final key = _preferenceKey;
    final value = jsonEncode({'favorites': _favorites.toList()});
    _pendingWrite = _pendingWrite.then((_) async {
      try {
        await widget.preferenceStore.write(key, value);
      } catch (_) {
        if (mounted) {
          ScaffoldMessenger.maybeOf(context)?.showSnackBar(
            const SnackBar(
              content: Text(
                'Could not save wallet preferences on this device.',
              ),
            ),
          );
        }
      }
    });
  }

  void _toggleFavorite(String id) {
    setState(() {
      if (!_favorites.remove(id)) _favorites.add(id);
    });
    _savePreferences();
  }

  List<CustomerMembership> _filtered(CustomerViewModel model) {
    final records = model.memberships.where((item) {
      if (!item.businessName.toLowerCase().contains(_query)) return false;
      return switch (_status) {
        null => true,
        _StatusFilter.active => item.isActiveAt(model.now),
        _StatusFilter.expired => item.statusAt(model.now) == 'Expired',
      };
    }).toList();
    int time(DateTime? value) => value?.millisecondsSinceEpoch ?? 0;
    records.sort((a, b) {
      final pinned = (_favorites.contains(b.id) ? 1 : 0).compareTo(
        _favorites.contains(a.id) ? 1 : 0,
      );
      if (pinned != 0) return pinned;
      final compared = time(b.discountLastActivityAt)
          .compareTo(time(a.discountLastActivityAt));
      return compared != 0
          ? compared
          : a.businessName.toLowerCase().compareTo(
              b.businessName.toLowerCase(),
            );
    });
    return records;
  }

  void _open(CustomerMembership record) => Navigator.push(
    context,
    customerRoute(
      context,
      ActiveMembershipScreen(model: widget.model, membership: record),
    ),
  );

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final records = _filtered(model);
      Widget card(CustomerMembership record) => CustomerWalletCard(
        key: ValueKey((record.businessId, record.id)),
        membership: record,
        now: model.now,
        favorite: _favorites.contains(record.id),
        onFavorite: () => _toggleFavorite(record.id),
        onTap: () => _open(record),
      );

      return CustomerPageBody(
        children: [
          const CustomerHeader('Membership Wallet'),
          const SizedBox(height: 14),
          CustomerSearchField(
            key: ValueKey(model.uid),
            hint: 'Search subscribed businesses',
            onChanged: (value) => setState(() {
              _query = value.trim().toLowerCase();
            }),
            suffix: PopupMenuButton<_StatusFilter>(
              position: PopupMenuPosition.under,
              tooltip: _status == null
                  ? 'Filter memberships'
                  : 'Filter memberships: ${_status!.label}',
              icon: Badge(
                isLabelVisible: _status != null,
                backgroundColor: customerAccent,
                child: const Icon(Icons.tune_rounded, color: customerInk),
              ),
              onSelected: (value) => setState(() {
                _status = _status == value ? null : value;
              }),
              itemBuilder: (_) => [
                for (final status in _StatusFilter.values)
                  CheckedPopupMenuItem(
                    value: status,
                    checked: _status == status,
                    child: Text(status.label),
                  ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (model.membershipError != null)
            CustomerMessage(
              icon: Icons.cloud_off_outlined,
              title: 'Could not load memberships',
              actionLabel: 'Try again',
              onAction: model.watchMemberships,
            )
          else if (model.loadingMemberships && model.memberships.isEmpty)
            const SkeletonRows(
              label: 'Loading memberships',
              leadingSize: 42,
              lines: 4,
            )
          else if (records.isEmpty)
            CustomerMessage(
              icon: Icons.card_membership_outlined,
              title: model.memberships.isEmpty
                  ? 'No memberships yet'
                  : 'No matching memberships',
              detail: model.memberships.isEmpty
                  ? 'Browse businesses to find available membership plans.'
                  : null,
              actionLabel: model.memberships.isEmpty
                  ? 'Browse Businesses'
                  : null,
              onAction: model.memberships.isEmpty ? widget.onExplore : null,
            )
          else
            for (final (index, record) in records.indexed) ...[
              if (index > 0) const SizedBox(height: 20),
              card(record),
            ],
        ],
      );
    },
  );
}

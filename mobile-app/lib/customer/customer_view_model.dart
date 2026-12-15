import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:flutter/foundation.dart';

import '../accounts.dart';
import 'data/customer_experience_repository.dart';
import 'models/customer_business.dart';
import 'models/customer_membership.dart';

enum CustomerDiscovery { all, newBusinesses, topPicks, trending }

enum CustomerSort { name, newest, popularity, inYourArea }

class CustomerViewModel extends ChangeNotifier {
  CustomerViewModel({
    required this.uid,
    required this.repository,
    this._profile = const AccountProfile(role: AccountRole.customer, name: ''),
    this._saveProfile,
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;

  final String uid;
  final CustomerExperienceRepository repository;
  final Future<void> Function(AccountProfile)? _saveProfile;
  AccountProfile _profile;
  AccountProfile get profile => _profile;
  final DateTime Function() _clock;
  final _catalog = <String, CustomerBusiness>{};
  StreamSubscription<CustomerMembershipSnapshot>? _membershipUpdates;
  StreamSubscription<List<CustomerNotice>>? _notificationUpdates;
  Timer? _refreshClock;
  Future<void>? _catalogRefresh;
  Future<void>? _catalogPage;
  Future<CustomerCatalogPage?>? _prefetchedCatalogPage;
  Future<void>? _catalogCompletion;
  String? _cursor;
  int _catalogVersion = 0;
  bool _catalogRefreshFailed = false;
  bool _disposed = false;
  bool _membershipAccessDenied = false;
  bool membershipsConfirmed = false;

  bool loadingCatalog = true,
      loadingMemberships = true,
      loadingNotifications = true;
  String? catalogError, membershipError, notificationError;
  List<CustomerMembership> memberships = const [];
  List<CustomerNotice> notifications = const [];
  String area = '';

  Future<void> updateProfile(AccountProfile profile) async {
    final saveProfile = _saveProfile;
    if (saveProfile == null) {
      throw const AccountException('Profile updates are unavailable.');
    }
    await saveProfile(profile);
    if (_disposed) return;
    _profile = profile;
    notifyListeners();
  }

  DateTime get now => _clock();
  bool get hasMore => _cursor != null;
  bool get testMode => repository.testMode;
  bool get showEmptyMemberships =>
      !testMode &&
      !loadingMemberships &&
      memberships.isEmpty &&
      (membershipError == null || _membershipAccessDenied);
  List<CustomerMembership> get activeMemberships =>
      memberships.where((item) => item.isActiveAt(now)).toList(growable: false);
  int get totalSavingsPaise => memberships
      .where((item) => !item.testMode)
      .fold(0, (sum, item) => sum + item.savingsPaise);
  Iterable<CustomerMembership> get membershipPurchases => memberships.where(
    (membership) =>
        membership.paidAmountPaise > 0 && (testMode || !membership.testMode),
  );
  List<CustomerNotice> get visibleNotifications {
    final liveMembershipIds = testMode
        ? null
        : {
            for (final membership in memberships)
              if (!membership.testMode) membership.id,
          };
    final currentTime = now;
    return notifications.reversed
        .where(
          (notice) =>
              notice.visibleAt?.isAfter(currentTime) != true &&
              (liveMembershipIds == null ||
                  notice.membershipId.isEmpty ||
                  liveMembershipIds.contains(notice.membershipId)),
        )
        .toList(growable: false);
  }

  int get unreadCount =>
      visibleNotifications.where((notice) => !notice.read).length;
  List<String> get categories =>
      _catalog.values
          .map((business) => business.category)
          .where((category) => category.isNotEmpty)
          .toSet()
          .toList()
        ..sort();

  void start() {
    unawaited(reloadCatalog());
    if (repository case final CustomerCatalogCache cache) {
      unawaited(_restoreCatalog(cache, _catalogVersion));
    }
    watchMemberships();
    watchNotifications();
    _refreshClock = Timer.periodic(
      const Duration(minutes: 1),
      (_) => _changed(),
    );
  }

  Future<void> _restoreCatalog(CustomerCatalogCache cache, int version) async {
    final businesses = await cache.readCachedCatalog();
    if (_disposed ||
        version != _catalogVersion ||
        (!loadingCatalog && catalogError == null) ||
        _catalog.isNotEmpty ||
        businesses.isEmpty) {
      return;
    }
    for (final business in businesses) {
      _catalog[business.id] = business;
    }
    _changed();
  }

  Future<void> reloadCatalog() {
    if (_catalogRefresh case final refresh?) return refresh;
    final version = ++_catalogVersion;
    _catalogPage = null;
    _prefetchedCatalogPage = null;
    return _catalogRefresh =
        Future<void>.microtask(() => _loadPage(version, replace: true))
            .whenComplete(() {
              _catalogRefresh = null;
            });
  }

  Future<void> loadMore() async {
    if (_catalogPage case final pending?) return pending;
    if (loadingCatalog || _catalogRefresh != null || _disposed) return;
    if (_catalogRefreshFailed) {
      await reloadCatalog();
    } else if (hasMore) {
      final version = _catalogVersion;
      await (_catalogPage = _loadPage(version, replace: false).whenComplete(() {
        if (version == _catalogVersion) _catalogPage = null;
      }));
    }
  }

  void prefetchNextCatalogPage() {
    final cursor = _cursor;
    if (_disposed ||
        cursor == null ||
        loadingCatalog ||
        catalogError != null ||
        _catalogRefresh != null ||
        _prefetchedCatalogPage != null) {
      return;
    }
    _prefetchedCatalogPage = Future.sync(
      () => repository.loadCatalog(cursor: cursor),
    ).then<CustomerCatalogPage?>((page) => page, onError: (Object _) => null);
  }

  Future<void> completeCatalog() => _catalogCompletion ??=
      _loadRemainingCatalog().whenComplete(() => _catalogCompletion = null);

  Future<void> _loadRemainingCatalog() async {
    await _catalogRefresh;
    await _catalogPage;
    while (!_disposed && !loadingCatalog && catalogError == null && hasMore) {
      await loadMore();
    }
  }

  Future<void> _loadPage(int version, {required bool replace}) async {
    if (_disposed) return;
    loadingCatalog = true;
    catalogError = null;
    _changed();
    var cursor = replace ? null : _cursor;
    final prefetchedPage = replace ? null : _prefetchedCatalogPage;
    _prefetchedCatalogPage = null;
    try {
      // Skip empty batches caused by published businesses without an available plan.
      CustomerCatalogPage page;
      var prefetched = prefetchedPage == null ? null : await prefetchedPage;
      do {
        if (_disposed || version != _catalogVersion) return;
        page = prefetched ?? await repository.loadCatalog(cursor: cursor);
        prefetched = null;
        if (_disposed || version != _catalogVersion) return;
        cursor = page.cursor;
        if (!replace) _cursor = cursor;
      } while (page.businesses.isEmpty && cursor != null);
      if (replace) _catalog.clear();
      for (final business in page.businesses) {
        _catalog[business.id] = business;
      }
      _cursor = cursor;
      _catalogRefreshFailed = false;
    } catch (error) {
      if (_disposed || version != _catalogVersion) return;
      _catalogRefreshFailed = replace;
      catalogError = accountError(error);
    } finally {
      if (version == _catalogVersion) {
        loadingCatalog = false;
        _changed();
      }
    }
  }

  void watchMemberships() {
    unawaited(_membershipUpdates?.cancel());
    loadingMemberships = true;
    membershipsConfirmed = false;
    membershipError = null;
    _membershipAccessDenied = false;
    _membershipUpdates = repository
        .watchMemberships(uid)
        .listen(
          (snapshot) {
            memberships = [...snapshot.records]
              ..sort(
                (a, b) => (b.expiry?.millisecondsSinceEpoch ?? 0).compareTo(
                  a.expiry?.millisecondsSinceEpoch ?? 0,
                ),
              );
            loadingMemberships = false;
            membershipsConfirmed = !snapshot.fromCache;
            membershipError = null;
            _membershipAccessDenied = false;
            _changed();
          },
          onError: (Object error) {
            loadingMemberships = false;
            membershipsConfirmed = false;
            membershipError = accountError(error);
            _membershipAccessDenied =
                error is FirebaseException &&
                error.plugin == 'cloud_firestore' &&
                error.code == 'permission-denied';
            _changed();
          },
        );
    _changed();
  }

  void watchNotifications() {
    unawaited(_notificationUpdates?.cancel());
    loadingNotifications = true;
    notificationError = null;
    _notificationUpdates = repository
        .watchNotifications(uid)
        .listen(
          (records) {
            notifications = records;
            loadingNotifications = false;
            notificationError = null;
            _changed();
          },
          onError: (Object error) {
            loadingNotifications = false;
            notificationError = accountError(error);
            _changed();
          },
        );
    _changed();
  }

  void setArea(String value) {
    area = value.trim();
    _changed();
  }

  List<CustomerMembership> activeFor(CustomerBusiness business) =>
      activeMemberships
          .where(
            (item) =>
                item.businessId == business.id &&
                item.testMode == business.checkoutTestMode,
          )
          .toList(growable: false);

  CustomerBusiness? catalogBusiness(String id) => _catalog[id];

  List<CustomerBusiness> businesses({
    String search = '',
    bool searchLocation = true,
    String category = '',
    String location = '',
    int? maximumPrice,
    int? minimumDiscount,
    CustomerDiscovery discovery = CustomerDiscovery.all,
    CustomerSort sort = CustomerSort.name,
  }) {
    final query = search.trim().toLowerCase();
    final words = query.isEmpty
        ? const <String>[]
        : query.split(RegExp(r'\s+'));
    final place = location.trim().toLowerCase();
    final selectedCategory = _categoryKey(category);
    final today = now;
    bool inArea(CustomerBusiness business) =>
        area.isNotEmpty &&
        business.location.toLowerCase().contains(area.toLowerCase());
    final matches = _catalog.values.where((business) {
      final haystack = [
        business.name,
        business.category,
        if (searchLocation) business.location,
      ].join(' ').toLowerCase();
      return words.every(haystack.contains) &&
          (selectedCategory.isEmpty ||
              _categoryKey(business.category) == selectedCategory) &&
          (place.isEmpty ||
              '${business.location} ${business.address}'.toLowerCase().contains(
                place,
              )) &&
          ((maximumPrice == null && minimumDiscount == null) ||
              business.plans.any(
                (plan) =>
                    (maximumPrice == null || plan.pricePaise <= maximumPrice) &&
                    (minimumDiscount == null ||
                        plan.maximumDiscount >= minimumDiscount),
              )) &&
          switch (discovery) {
            CustomerDiscovery.all => true,
            CustomerDiscovery.newBusinesses =>
              business.createdAt != null &&
                  !business.createdAt!.isAfter(today) &&
                  today.difference(business.createdAt!).inDays < 30,
            CustomerDiscovery.topPicks => business.featured,
            CustomerDiscovery.trending => business.trending,
          };
    }).toList();
    return matches..sort((a, b) {
      final primary = switch (sort) {
        CustomerSort.newest =>
          (b.createdAt?.millisecondsSinceEpoch ?? 0).compareTo(
            a.createdAt?.millisecondsSinceEpoch ?? 0,
          ),
        CustomerSort.popularity => (b.popularity ?? -1).compareTo(
          a.popularity ?? -1,
        ),
        CustomerSort.inYourArea => (inArea(b) ? 1 : 0).compareTo(
          inArea(a) ? 1 : 0,
        ),
        CustomerSort.name => 0,
      };
      return primary == 0
          ? a.name.toLowerCase().compareTo(b.name.toLowerCase())
          : primary;
    });
  }

  static String _categoryKey(String category) =>
      switch (category.trim().toLowerCase()) {
        'dining' || 'food & dining' => 'food & dining',
        'wellness' || 'health & wellness' => 'health & wellness',
        'shopping' || 'retail and shopping' => 'retail and shopping',
        final value => value,
      };

  Future<void> markRead(String id) => repository.markRead(uid, id);
  Future<CustomerBillQuote> quoteBill(String id, int paise) =>
      repository.quoteBill(id, paise);
  Future<CustomerMembership> loadMembership(String id) async {
    final record = await repository.getMembership(uid, id);
    if (!_disposed) {
      memberships = [record, ...memberships.where((item) => item.id != id)]
        ..sort(
          (a, b) => (b.expiry?.millisecondsSinceEpoch ?? 0).compareTo(
            a.expiry?.millisecondsSinceEpoch ?? 0,
          ),
        );
      _changed();
    }
    return record;
  }

  void _changed() {
    if (!_disposed) notifyListeners();
  }

  @override
  void dispose() {
    _disposed = true;
    _refreshClock?.cancel();
    unawaited(_membershipUpdates?.cancel());
    unawaited(_notificationUpdates?.cancel());
    super.dispose();
  }
}

int? parseCustomerBill(String input) {
  final value = input.trim();
  if (!RegExp(r'^\d{1,7}(?:\.\d{1,2})?$').hasMatch(value)) return null;
  final [whole, ...fraction] = value.split('.');
  final paise =
      int.parse(whole) * 100 +
      (fraction.isEmpty ? 0 : int.parse(fraction.single.padRight(2, '0')));
  return paise > 0 && paise <= 100000000 ? paise : null;
}

import 'dart:async';

import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../subberry_mark.dart';
import '../customer_view_model.dart';
import '../models/customer_business.dart';
import 'customer_components.dart';

const _homeCategories = [
  'Food & Dining',
  'Fitness',
  'Pet Care',
  'Salon & Grooming',
  'Retail and Shopping',
];

class CustomerHomeScreen extends StatelessWidget {
  const CustomerHomeScreen({
    super.key,
    required this.model,
    required this.onBusiness,
    required this.onNotifications,
    required this.onWallet,
    required this.onBrowse,
  });

  final CustomerViewModel model;
  final ValueChanged<CustomerBusiness> onBusiness;
  final VoidCallback onNotifications, onWallet;
  final ValueChanged<String> onBrowse;

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: model,
    builder: (context, _) {
      final businesses = model.businesses();
      final popular = model
          .businesses(sort: CustomerSort.popularity)
          .where((business) => business.plans.isNotEmpty);
      final featured = [
        ...popular.where((business) => business.featured),
        ...popular.where((business) => !business.featured),
      ].take(4).toList();
      final firstName = model.profile.name.trim().split(RegExp(r'\s+')).first;
      return _catalogBody(
        model: model,
        results: businesses,
        onBusiness: onBusiness,
        onLoadMore: model.loadMore,
        onRefresh: model.reloadCatalog,
        showMembershipStatus: true,
        header: [
          _HomeHeader(
            wallet: IconButton(
              tooltip: 'Membership Wallet',
              onPressed: onWallet,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                side: const BorderSide(color: customerLine),
                foregroundColor: customerAction,
              ),
              icon: Badge.count(
                count: model.activeMemberships.length,
                backgroundColor: customerAccent,
                textColor: customerInk,
                isLabelVisible:
                    !model.loadingMemberships && model.membershipError == null,
                child: const Icon(
                  Icons.account_balance_wallet_outlined,
                  size: 21,
                ),
              ),
            ),
            notifications: IconButton(
              tooltip: 'Notifications',
              onPressed: onNotifications,
              style: IconButton.styleFrom(
                backgroundColor: Colors.white,
                side: const BorderSide(color: customerLine),
                foregroundColor: customerAction,
              ),
              icon: Badge(
                backgroundColor: customerAccent,
                isLabelVisible: model.unreadCount > 0,
                child: const Icon(Icons.notifications_none_rounded, size: 21),
              ),
            ),
          ),
          const SizedBox(height: 14),
          _WelcomeBanner(
            greeting: firstName.isEmpty
                ? 'Welcome to Subberry'
                : 'Hi, $firstName',
            onBrowse: () => onBrowse(''),
          ),
          const SizedBox(height: 20),
          const CustomerHeader('Categories', section: true),
          const SizedBox(height: 10),
          _CategoryRail(onSelected: onBrowse),
          if (featured.isNotEmpty) ...[
            const SizedBox(height: 20),
            const CustomerHeader('Top Memberships', section: true),
            const SizedBox(height: 10),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: IntrinsicHeight(
                child: Row(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  spacing: 10,
                  children: [
                    for (final business in featured)
                      SizedBox(
                        width: 160,
                        child: CustomerBusinessCard(
                          key: ValueKey('top-${business.id}'),
                          business: business,
                          compact: true,
                          hasActiveMembership: model
                              .activeFor(business)
                              .isNotEmpty,
                          onTap: () => onBusiness(business),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          ],
          const SizedBox(height: 20),
          Row(
            children: [
              const Expanded(
                child: CustomerHeader('Discover Businesses', section: true),
              ),
              IconButton(
                tooltip: 'Search businesses',
                onPressed: () => onBrowse(''),
                icon: const Icon(Icons.search_rounded),
              ),
            ],
          ),
          const SizedBox(height: 4),
        ],
      );
    },
  );
}

class _WelcomeBanner extends StatelessWidget {
  const _WelcomeBanner({required this.greeting, required this.onBrowse});

  final String greeting;
  final VoidCallback onBrowse;

  @override
  Widget build(BuildContext context) => ClipRRect(
    borderRadius: BorderRadius.circular(20),
    child: Stack(
      children: [
        const Positioned.fill(
          child: DecoratedBox(
            decoration: BoxDecoration(gradient: customerGradient),
          ),
        ),
        PositionedDirectional(
          end: -30,
          top: -37,
          child: ExcludeSemantics(
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                color: customerAccent.withValues(alpha: .19),
              ),
              child: Padding(
                padding: const EdgeInsets.all(32),
                child: SizedBox.square(
                  dimension: 86,
                  child: FittedBox(
                    child: SubberryMark(
                      lightColor: customerAccent.withValues(alpha: .42),
                      darkColor: Colors.white.withValues(alpha: .34),
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                greeting,
                style: const TextStyle(color: customerTint, fontSize: 12),
              ),
              const SizedBox(height: 5),
              Text(
                'Shop. Return.\nGet rewarded.',
                style: Theme.of(context).textTheme.titleLarge?.copyWith(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                  height: 1.13,
                ),
              ),
              const SizedBox(height: 9),
              FilledButton(
                onPressed: onBrowse,
                style: FilledButton.styleFrom(
                  backgroundColor: customerAccent,
                  foregroundColor: customerInk,
                ),
                child: const Text('Explore Businesses'),
              ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CustomerBusinessSearchScreen extends StatefulWidget {
  const CustomerBusinessSearchScreen({
    super.key,
    required this.model,
    required this.onBusiness,
    required this.initialCategory,
    this.title = 'Explore Businesses',
  });

  final CustomerViewModel model;
  final ValueChanged<CustomerBusiness> onBusiness;
  final String initialCategory;
  final String title;

  @override
  State<CustomerBusinessSearchScreen> createState() =>
      _CustomerBusinessSearchScreenState();
}

class _CustomerBusinessSearchScreenState
    extends State<CustomerBusinessSearchScreen> {
  final _search = TextEditingController();
  late String _category = widget.initialCategory;
  CustomerDiscovery _filter = CustomerDiscovery.all;
  Timer? _catalogSearch;

  @override
  void initState() {
    super.initState();
    if (_usesFilters) unawaited(widget.model.completeCatalog());
  }

  @override
  void dispose() {
    _catalogSearch?.cancel();
    _search.dispose();
    super.dispose();
  }

  bool get _usesFilters =>
      _search.text.trim().isNotEmpty ||
      _category.isNotEmpty ||
      _filter != CustomerDiscovery.all;

  void _requestCatalog() {
    _catalogSearch?.cancel();
    if (_usesFilters) {
      _catalogSearch = Timer(
        const Duration(milliseconds: 300),
        widget.model.completeCatalog,
      );
    }
  }

  void _changeFilters(VoidCallback change) {
    setState(change);
    _requestCatalog();
  }

  Future<void> _refreshCatalog() async {
    await widget.model.reloadCatalog();
    if (mounted && _usesFilters) await widget.model.completeCatalog();
  }

  Future<void> _loadMore() async {
    await widget.model.loadMore();
    if (mounted && _usesFilters) await widget.model.completeCatalog();
  }

  @override
  Widget build(BuildContext context) => Scaffold(
    appBar: AppBar(title: Text(widget.title)),
    body: SafeArea(
      child: ListenableBuilder(
        listenable: widget.model,
        builder: (context, _) => _catalogBody(
          model: widget.model,
          results: widget.model.businesses(
            search: _search.text,
            searchLocation: false,
            category: _category,
            discovery: _filter,
            sort: _filter == CustomerDiscovery.newBusinesses
                ? CustomerSort.newest
                : CustomerSort.name,
          ),
          onBusiness: widget.onBusiness,
          onLoadMore: _loadMore,
          onRefresh: _refreshCatalog,
          header: [
            CustomerSearchField(
              controller: _search,
              hint: 'Search businesses',
              onChanged: (_) => _changeFilters(() {}),
              onClear: _search.text.isEmpty
                  ? null
                  : () => _changeFilters(_search.clear),
            ),
            if (_category.isNotEmpty) ...[
              const SizedBox(height: 8),
              Align(
                alignment: AlignmentDirectional.centerStart,
                child: InputChip(
                  label: Text(_category),
                  onDeleted: () => _changeFilters(() => _category = ''),
                ),
              ),
            ],
            const SizedBox(height: 10),
            Wrap(
              spacing: 7,
              children: [
                for (final (filter, label) in const [
                  (CustomerDiscovery.all, 'All'),
                  (CustomerDiscovery.newBusinesses, 'New'),
                  (CustomerDiscovery.topPicks, 'Top Picks'),
                  (CustomerDiscovery.trending, 'Trending'),
                ])
                  CustomerChoice(
                    label: label,
                    value: filter,
                    selected: _filter,
                    onSelected: (value) =>
                        _changeFilters(() => _filter = value),
                  ),
              ],
            ),
            const SizedBox(height: 10),
          ],
        ),
      ),
    ),
  );
}

Widget _catalogBody({
  required CustomerViewModel model,
  required List<CustomerBusiness> results,
  required ValueChanged<CustomerBusiness> onBusiness,
  required Future<void> Function() onLoadMore,
  required Future<void> Function() onRefresh,
  required List<Widget> header,
  bool showMembershipStatus = false,
}) {
  final footer = [
    if (results.isEmpty && model.loadingCatalog)
      const SkeletonRows(label: 'Loading businesses', leadingSize: 44)
    else if (results.isEmpty && model.catalogError == null && !model.hasMore)
      const CustomerMessage(
        icon: Icons.search_off_rounded,
        title: 'No businesses found',
        detail: 'Try a different search or change your filters.',
      ),
    if (model.catalogError != null)
      CustomerMessage(
        icon: Icons.cloud_off_outlined,
        title: results.isEmpty
            ? 'Could not load businesses'
            : 'Could not update businesses',
        detail: results.isEmpty
            ? 'Try loading the business directory again.'
            : 'Your last loaded results are still available.',
        actionLabel: 'Try again',
        onAction: onLoadMore,
      )
    else if (model.hasMore)
      OutlinedButton(
        onPressed: model.loadingCatalog ? null : onLoadMore,
        child: Text(model.loadingCatalog ? 'Loading…' : 'Load more businesses'),
      ),
  ];
  final body = CustomerPageBody.builder(
    SliverChildBuilderDelegate((context, index) {
      if (index < header.length) return header[index];
      final resultIndex = index - header.length;
      if (resultIndex >= results.length) {
        return footer[resultIndex - results.length];
      }
      final business = results[resultIndex];
      return Padding(
        key: ValueKey('catalog-row-${business.id}'),
        padding: const EdgeInsets.only(bottom: 10),
        child: CustomerBusinessCard(
          key: ValueKey('discover-${business.id}'),
          business: business,
          hasActiveMembership:
              showMembershipStatus && model.activeFor(business).isNotEmpty,
          onTap: () => onBusiness(business),
        ),
      );
    }, childCount: header.length + results.length + footer.length),
    onRefresh: onRefresh,
  );
  return NotificationListener<ScrollUpdateNotification>(
    onNotification: (notification) {
      if (notification.depth == 0 &&
          notification.metrics.axis == Axis.vertical &&
          notification.metrics.extentAfter < 450) {
        model.prefetchNextCatalogPage();
      }
      return false;
    },
    child: body,
  );
}

class _CategoryRail extends StatelessWidget {
  const _CategoryRail({required this.onSelected});

  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const spacing = 5.0;
      final tileWidth =
          (constraints.maxWidth - spacing * (_homeCategories.length - 1)) /
          _homeCategories.length;
      return SingleChildScrollView(
        key: const ValueKey('customer-category-rail'),
        scrollDirection: Axis.horizontal,
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          spacing: spacing,
          children: [
            for (final category in _homeCategories)
              SizedBox(
                width: tileWidth.clamp(52.0, 76.0),
                child: _CategoryFilter(
                  name: category,
                  onTap: () => onSelected(category),
                ),
              ),
          ],
        ),
      );
    },
  );
}

class _CategoryFilter extends StatelessWidget {
  const _CategoryFilter({required this.name, required this.onTap});

  final String name;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final category = name.trim().toLowerCase();
    final (photo, tint) = switch (category) {
      'food & dining' ||
      'cafés' ||
      'dining' => ('food-dining', const Color(0xFFFBF3EA)),
      'fitness' ||
      'health & wellness' ||
      'wellness' => ('fitness', const Color(0xFFEDF7F0)),
      'pet care' => ('pet-care', const Color(0xFFFCF7E6)),
      'salon & grooming' => ('salon-grooming', const Color(0xFFFAEEF3)),
      'retail and shopping' || 'shopping' => ('retail-shopping', customerTint),
      _ => ('local-business', const Color(0xFFEDF4FA)),
    };
    return Semantics(
      button: true,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Column(
            children: [
              Ink(
                width: 48,
                height: 48,
                decoration: BoxDecoration(
                  shape: BoxShape.circle,
                  color: tint,
                  image: DecorationImage(
                    image: AssetImage('assets/category_photos/$photo.jpg'),
                    fit: BoxFit.cover,
                  ),
                ),
              ),
              const SizedBox(height: 4),
              Text(
                category == 'retail and shopping' ? 'Retail & Shopping' : name,
                textAlign: TextAlign.center,
                style: const TextStyle(
                  color: customerInk,
                  fontSize: 10,
                  height: 1.2,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({required this.notifications, required this.wallet});

  final Widget notifications, wallet;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 26,
                height: 26,
                padding: const EdgeInsets.all(4),
                decoration: BoxDecoration(
                  color: customerInk,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const FittedBox(
                  child: SubberryMark(
                    lightColor: customerAccent,
                    darkColor: Colors.white,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 8),
            Flexible(
              child: Text(
                'subberry',
                semanticsLabel: 'Subberry',
                style: Theme.of(context).textTheme.titleMedium
                    ?.copyWith(fontWeight: FontWeight.w700, letterSpacing: -.4),
              ),
            ),
          ],
        ),
      ),
      const SizedBox(width: 4),
      wallet,
      const SizedBox(width: 4),
      notifications,
    ],
  );
}

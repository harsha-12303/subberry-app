import 'dart:async';

import 'package:flutter/material.dart';

import '../../business/data/business_categories.dart';
import '../../loading_ui.dart';
import '../../subberry_mark.dart';
import '../customer_view_model.dart';
import '../models/customer_business.dart';
import 'customer_components.dart';
import 'customer_membership_screens.dart';

enum _BusinessPreviewAction { view, pay }

class CustomerDiscoveryScreen extends StatefulWidget {
  const CustomerDiscoveryScreen({
    super.key,
    required this.home,
    required this.name,
    required this.model,
    required this.onBusiness,
    required this.onNotifications,
    required this.onSubscriptions,
  });

  final bool home;
  final String name;
  final CustomerViewModel model;
  final ValueChanged<CustomerBusiness> onBusiness;
  final VoidCallback onNotifications, onSubscriptions;

  @override
  State<CustomerDiscoveryScreen> createState() =>
      _CustomerDiscoveryScreenState();
}

class _CustomerDiscoveryScreenState extends State<CustomerDiscoveryScreen> {
  final _search = TextEditingController();
  String _category = '', _location = '';
  int? _price, _discount;
  CustomerDiscovery _filter = CustomerDiscovery.all;
  CustomerSort _sort = CustomerSort.name;
  bool _filtersOpen = false;
  Timer? _catalogSearch;

  static const _homeCategories = [
    'Food & Dining',
    'Fitness',
    'Pet Care',
    'Salon & Grooming',
    'Retail and Shopping',
    'More',
  ];

  @override
  void dispose() {
    _catalogSearch?.cancel();
    _search.dispose();
    super.dispose();
  }

  List<CustomerBusiness> get _results => widget.model.businesses(
    search: _search.text,
    category: _category,
    location: _location,
    maximumPrice: _price,
    minimumDiscount: _discount,
    discovery: _filter,
    sort: _filter == CustomerDiscovery.newBusinesses
        ? CustomerSort.newest
        : _sort,
  );

  bool get _usesFilters =>
      _search.text.trim().isNotEmpty ||
      _category.isNotEmpty ||
      _location.trim().isNotEmpty ||
      _price != null ||
      _discount != null ||
      _filter != CustomerDiscovery.all ||
      _sort != CustomerSort.name;

  void _changeFilters(VoidCallback change) {
    setState(change);
    _catalogSearch?.cancel();
    if (_usesFilters) {
      _catalogSearch = Timer(
        const Duration(milliseconds: 300),
        widget.model.completeCatalog,
      );
    }
  }

  Future<void> _refreshCatalog() async {
    await widget.model.reloadCatalog();
    if (mounted && _usesFilters) await widget.model.completeCatalog();
  }

  Future<void> _loadMore() async {
    await widget.model.loadMore();
    if (mounted && _usesFilters) await widget.model.completeCatalog();
  }

  Future<void> _changeLocation() async {
    var city = widget.model.area;
    final selected = await showModalBottomSheet<String>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => CustomerSheet(
        title: 'Set your location',
        children: [
          TextFormField(
            initialValue: city,
            textCapitalization: TextCapitalization.words,
            textInputAction: TextInputAction.done,
            decoration: const InputDecoration(labelText: 'City or area'),
            onChanged: (value) => city = value.trim(),
            onFieldSubmitted: (_) => Navigator.pop(context, city),
          ),
          const SizedBox(height: 12),
          FilledButton(
            onPressed: () => Navigator.pop(context, city),
            style: FilledButton.styleFrom(
              backgroundColor: customerAccent,
              foregroundColor: customerInk,
            ),
            child: const Text('Save location'),
          ),
        ],
      ),
    );
    if (mounted && selected != null) widget.model.setArea(selected);
  }

  Future<void> _openPreview(CustomerBusiness business) async {
    final memberships = widget.model.activeFor(business);
    final membership = memberships.firstOrNull;
    final plan = membership?.plan ?? business.plans.firstOrNull;
    final open = await showModalBottomSheet<_BusinessPreviewAction>(
      context: context,
      isScrollControlled: true,
      useSafeArea: true,
      showDragHandle: true,
      builder: (context) => CustomerSheet(
        title: business.name,
        children: [
          if (plan != null) ...[
            CustomerCard(
              color: customerTint,
              child: Column(
                children: [
                  CustomerLabelValue('Membership fee', customerPlanPrice(plan)),
                  CustomerLabelValue('Discount', customerPlanDiscount(plan)),
                  CustomerLabelValue(
                    'Minimum bill',
                    moneyLabel(plan.minimumBillPaise),
                  ),
                  if (membership != null)
                    CustomerLabelValue(
                      'Your current discount',
                      discountLabel(membership.discountAt(widget.model.now)),
                    ),
                ],
              ),
            ),
            const SizedBox(height: 10),
          ],
          if (membership != null &&
              !membership.testMode &&
              memberships.length == 1) ...[
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, _BusinessPreviewAction.pay),
              child: const Text('Pay Bill'),
            ),
            TextButton(
              onPressed: () =>
                  Navigator.pop(context, _BusinessPreviewAction.view),
              child: const Text('View business'),
            ),
          ] else
            FilledButton(
              onPressed: () =>
                  Navigator.pop(context, _BusinessPreviewAction.view),
              child: const Text('View business'),
            ),
        ],
      ),
    );
    if (!mounted) return;
    if (open == _BusinessPreviewAction.view) widget.onBusiness(business);
    if (open == _BusinessPreviewAction.pay && membership != null) {
      await Navigator.of(context).push(
        customerRoute(
          context,
          CustomerPayBillScreen(model: widget.model, membership: membership),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) => ListenableBuilder(
    listenable: widget.model,
    builder: (context, _) {
      final model = widget.model;
      final results = _results;
      final title = Theme.of(context).textTheme;
      final notifications = IconButton(
        tooltip: 'Notifications',
        onPressed: widget.onNotifications,
        style: IconButton.styleFrom(
          backgroundColor: Colors.white,
          side: const BorderSide(color: customerLine),
          foregroundColor: customerAction,
        ),
        icon: Badge(
          backgroundColor: customerAccent,
          textColor: customerInk,
          isLabelVisible: model.unreadCount > 0,
          label: Text('${model.unreadCount}'),
          child: const Icon(Icons.notifications_none_rounded, size: 22),
        ),
      );
      return CustomerPageBody(
        onRefresh: _refreshCatalog,
        children: [
          if (widget.home) ...[
            _HomeHeader(
              area: model.area,
              onLocation: _changeLocation,
              notifications: notifications,
            ),
            const SizedBox(height: 12),
            Semantics(
              header: true,
              child: Text(
                widget.name.trim().isEmpty
                    ? 'Welcome'
                    : 'Hi, ${widget.name.trim().split(RegExp(r'\s+')).first}',
                style: title.headlineSmall?.copyWith(
                  fontWeight: FontWeight.w600,
                  letterSpacing: -.5,
                ),
              ),
            ),
          ] else
            CustomerHeader('Explore', action: notifications),
          const SizedBox(height: 11),
          Row(
            children: [
              Expanded(
                child: CustomerSearchField(
                  controller: _search,
                  hint: 'Search businesses',
                  onChanged: (_) => _changeFilters(() {}),
                  onClear: _search.text.isEmpty
                      ? null
                      : () => _changeFilters(_search.clear),
                ),
              ),
              if (!widget.home) ...[
                const SizedBox(width: 8),
                IconButton(
                  tooltip: 'Filters',
                  isSelected: _filtersOpen,
                  style: IconButton.styleFrom(
                    backgroundColor:
                        _filtersOpen ||
                            _location.isNotEmpty ||
                            _price != null ||
                            _discount != null ||
                            _sort != CustomerSort.name
                        ? customerTint
                        : Colors.white,
                    foregroundColor: customerAction,
                    side: const BorderSide(color: customerLine),
                    shape: RoundedRectangleBorder(
                      borderRadius: BorderRadius.circular(
                        customerControlRadius,
                      ),
                    ),
                  ),
                  onPressed: () => setState(() => _filtersOpen = !_filtersOpen),
                  icon: const Icon(Icons.tune_rounded),
                ),
              ],
            ],
          ),
          if (_filtersOpen) ...[const SizedBox(height: 10), _advancedFilters()],

          if (widget.home) ...[
            const SizedBox(height: 12),
            _DiscountSummary(model: model, onTap: widget.onSubscriptions),
            const SizedBox(height: 14),
            _CategoryFilters(
              categories: {..._homeCategories, ...model.categories},
              selected: _category,
              onSelected: _selectCategory,
            ),
          ] else ...[
            const SizedBox(height: 16),
            Wrap(
              alignment: WrapAlignment.spaceBetween,
              crossAxisAlignment: WrapCrossAlignment.center,
              spacing: 8,
              children: [
                Text(
                  'Categories',
                  style: title.titleMedium?.copyWith(
                    fontWeight: FontWeight.w700,
                  ),
                ),
                CustomerChoice(
                  label: 'All categories',
                  selected: _category,
                  value: '',
                  onSelected: _selectCategory,
                ),
              ],
            ),
            const SizedBox(height: 6),
            _CategoryFilters(
              categories: {
                ..._homeCategories,
                for (final category in businessCategories) category.name,
                ...model.categories,
              },
              selected: _category,
              onSelected: _selectCategory,
            ),
          ],
          SizedBox(height: widget.home ? 8 : 14),
          Semantics(
            header: true,
            child: Text(
              widget.home ? 'Discover businesses' : 'Businesses',
              style: title.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          if (widget.home) ...[
            const SizedBox(height: 6),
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
          ],
          const SizedBox(height: 9),
          if (results.isEmpty && model.loadingCatalog)
            const SkeletonRows(label: 'Loading businesses', leadingSize: 44)
          else if (results.isEmpty &&
              model.catalogError == null &&
              !model.hasMore)
            const CustomerMessage(
              icon: Icons.search_off_rounded,
              title: 'No businesses found',
              detail: 'Try a different search or change your filters.',
            ),
          for (final business in results)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: CustomerBusinessCard(
                business: business,
                hasMembership: model.activeFor(business).isNotEmpty,
                onTap: () => widget.home
                    ? _openPreview(business)
                    : widget.onBusiness(business),
              ),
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
              onAction: _loadMore,
            )
          else if (model.hasMore)
            OutlinedButton(
              onPressed: model.loadingCatalog ? null : _loadMore,
              child: Text(
                model.loadingCatalog
                    ? 'Loading…'
                    : results.isEmpty
                    ? 'Search more businesses'
                    : 'Load more businesses',
              ),
            ),
        ],
      );
    },
  );

  void _selectCategory(String category) =>
      _changeFilters(() => _category = _category == category ? '' : category);

  Widget _advancedFilters() => CustomerCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TextFormField(
          initialValue: _location,
          decoration: const InputDecoration(labelText: 'Filter by location'),
          onChanged: (value) => _changeFilters(() => _location = value),
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: _price == null
              ? ''
              : (_price! / 100).toStringAsFixed(2),
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          decoration: const InputDecoration(
            labelText: 'Maximum membership price (₹)',
          ),
          onChanged: (value) => _changeFilters(
            () =>
                _price = value.trim().isEmpty ? null : parseCustomerBill(value),
          ),
        ),
        const SizedBox(height: 8),
        TextFormField(
          initialValue: _discount?.toString() ?? '',
          keyboardType: TextInputType.number,
          decoration: const InputDecoration(labelText: 'Minimum discount (%)'),
          onChanged: (value) =>
              _changeFilters(() => _discount = int.tryParse(value)),
        ),
        const SizedBox(height: 8),
        DropdownButtonFormField<CustomerSort>(
          initialValue: _sort,
          decoration: const InputDecoration(labelText: 'Sort by'),
          items: [
            const DropdownMenuItem(
              value: CustomerSort.name,
              child: Text('Business name'),
            ),
            const DropdownMenuItem(
              value: CustomerSort.newest,
              child: Text('Recently added'),
            ),
            const DropdownMenuItem(
              value: CustomerSort.popularity,
              child: Text('Popularity'),
            ),
            if (widget.model.area.isNotEmpty ||
                _sort == CustomerSort.inYourArea)
              const DropdownMenuItem(
                value: CustomerSort.inYourArea,
                child: Text('In your area'),
              ),
          ],
          onChanged: (value) {
            if (value != null) _changeFilters(() => _sort = value);
          },
        ),
      ],
    ),
  );
}

class _CategoryFilters extends StatelessWidget {
  const _CategoryFilters({
    required this.categories,
    required this.selected,
    required this.onSelected,
  });

  final Iterable<String> categories;
  final String selected;
  final ValueChanged<String> onSelected;

  @override
  Widget build(BuildContext context) => LayoutBuilder(
    builder: (context, constraints) {
      const gap = 5.0;
      const columns = 5;
      final minWidth = 16 + _CategoryFilter.captionHeight(context);
      final more = categories
          .where((name) => name.trim().toLowerCase() == 'more')
          .firstOrNull;
      final photoCategories = categories.where((name) => name != more);
      final width = ((constraints.maxWidth - gap * (columns - 1)) / columns)
          .clamp(minWidth, minWidth < 76 ? 76.0 : minWidth);
      final rowWidth = width * columns + gap * (columns - 1);
      final tiles = SizedBox(
        width: rowWidth,
        child: Wrap(
          spacing: gap,
          runSpacing: gap,
          children: [
            for (final category in photoCategories)
              SizedBox.square(
                dimension: width,
                child: _CategoryFilter(
                  name: category,
                  selected: selected == category,
                  onTap: () => onSelected(category),
                ),
              ),
          ],
        ),
      );
      final photoGrid = rowWidth > constraints.maxWidth + 0.001
          ? SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: tiles,
            )
          : Align(alignment: AlignmentDirectional.centerStart, child: tiles);
      if (more == null) return photoGrid;
      return Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          photoGrid,
          Align(
            alignment: AlignmentDirectional.centerEnd,
            child: IconButton(
              tooltip: 'More categories',
              isSelected: selected == more,
              onPressed: () => onSelected(more),
              icon: const Icon(Icons.more_horiz_rounded),
              style: IconButton.styleFrom(
                backgroundColor: selected == more ? customerInk : Colors.white,
                foregroundColor: selected == more ? Colors.white : customerInk,
                side: BorderSide(
                  color: selected == more ? customerInk : customerLine,
                ),
              ),
            ),
          ),
        ],
      );
    },
  );
}

class _CategoryFilter extends StatelessWidget {
  const _CategoryFilter({
    required this.name,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final bool selected;
  final VoidCallback onTap;

  static const _labelSize = 10.0;
  static const _lineHeight = 1.2;

  static double captionHeight(BuildContext context) =>
      MediaQuery.textScalerOf(context).scale(_labelSize) * _lineHeight * 2 + 4;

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
    final shape = RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(10),
      side: BorderSide(
        color: selected ? customerInk : Color.lerp(tint, customerLine, .65)!,
        width: selected ? 1.5 : 1,
      ),
    );
    return Semantics(
      button: true,
      selected: selected,
      child: Material(
        color: selected ? tint : Colors.white,
        shape: shape,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Stack(
            fit: StackFit.expand,
            children: [
              Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(4, 4, 4, 0),
                      child: Ink(
                        decoration: BoxDecoration(
                          borderRadius: BorderRadius.circular(6),
                          image: DecorationImage(
                            image: AssetImage(
                              'assets/category_photos/$photo.jpg',
                            ),
                            fit: BoxFit.cover,
                          ),
                        ),
                      ),
                    ),
                  ),
                  SizedBox(
                    height: captionHeight(context),
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 3),
                      child: Align(
                        alignment: Alignment.center,
                        child: Text(
                          category == 'retail and shopping'
                              ? 'Retail & Shopping'
                              : name,
                          textAlign: TextAlign.center,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            color: customerInk,
                            fontSize: _labelSize,
                            height: _lineHeight,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
              if (selected)
                const PositionedDirectional(
                  top: 7,
                  start: 7,
                  child: CircleAvatar(
                    radius: 10,
                    backgroundColor: customerInk,
                    child: Icon(
                      Icons.check_rounded,
                      size: 13,
                      color: Colors.white,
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

class _HomeHeader extends StatelessWidget {
  const _HomeHeader({
    required this.area,
    required this.onLocation,
    required this.notifications,
  });

  final String area;
  final VoidCallback onLocation;
  final Widget notifications;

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
      Flexible(
        child: Align(
          alignment: AlignmentDirectional.centerEnd,
          child: Tooltip(
            message: 'Set your location',
            child: OutlinedButton(
              onPressed: onLocation,
              style: OutlinedButton.styleFrom(
                backgroundColor: Colors.white,
                shape: const StadiumBorder(),
                padding: const EdgeInsets.symmetric(
                  horizontal: 10,
                  vertical: 6,
                ),
                minimumSize: const Size(0, 38),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  const Icon(Icons.place_outlined, size: 15),
                  const SizedBox(width: 3),
                  Flexible(
                    child: Text(
                      area.isEmpty ? 'Set location' : area,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
      const SizedBox(width: 4),
      notifications,
    ],
  );
}

class _DiscountSummary extends StatelessWidget {
  const _DiscountSummary({required this.model, required this.onTap});
  final CustomerViewModel model;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final active = model.activeMemberships;
    final businesses = {
      for (final membership in active) membership.businessId: membership,
    }.values.take(3).toList();
    return CustomerCard(
      padding: const EdgeInsets.symmetric(horizontal: 13, vertical: 9),
      onTap: onTap,
      child: Row(
        children: [
          if (businesses.isEmpty)
            const CustomerIconTile(Icons.local_offer_outlined, size: 34)
          else
            ExcludeSemantics(
              child: SizedBox(
                width: 30 + (businesses.length - 1) * 20,
                height: 30,
                child: Stack(
                  children: [
                    for (final (index, business) in businesses.indexed)
                      PositionedDirectional(
                        top: 0,
                        start: index * 20,
                        child: CircleAvatar(
                          radius: 15,
                          backgroundColor: Colors.white,
                          child: CustomerAvatar(
                            url: business.businessLogo,
                            size: 26,
                            initials:
                                business.businessName.characters.firstOrNull ??
                                '',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const Text(
                  'My Discounts',
                  style: TextStyle(fontWeight: FontWeight.w600),
                ),
                const SizedBox(height: 3),
                Wrap(
                  spacing: 7,
                  runSpacing: 3,
                  children: [
                    Text(
                      model.loadingMemberships
                          ? 'Checking memberships…'
                          : model.showEmptyMemberships
                          ? 'No memberships yet'
                          : model.membershipError != null
                          ? 'Memberships temporarily unavailable'
                          : '${active.length} active',
                      style: const TextStyle(
                        color: customerMuted,
                        fontSize: 12,
                      ),
                    ),
                    if (model.totalSavingsPaise > 0)
                      Text(
                        '${moneyLabel(model.totalSavingsPaise)} saved',
                        style: const TextStyle(
                          color: customerSuccess,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                  ],
                ),
              ],
            ),
          ),
          const Icon(
            Icons.chevron_right_rounded,
            color: customerMuted,
            size: 20,
          ),
        ],
      ),
    );
  }
}

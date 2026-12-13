import 'package:flutter/material.dart';

import '../../accounts.dart';
import '../../business/data/business_categories.dart';
import '../../subberry_tab_navigation.dart';
import '../../subberry_theme.dart';
import '../models/customer_business.dart';
import '../models/customer_membership.dart';

const customerInk = SubberryPalette.navy;
const customerAction = customerInk;
const customerAccent = SubberryPalette.lavender;
const customerMuted = SubberryPalette.muted;
const customerSurface = SubberryPalette.ivory;
const customerLine = SubberryPalette.line;
const customerTint = SubberryPalette.lavenderTint;
const customerSuccess = Color(0xFF246748);
const customerGradient = LinearGradient(
  begin: Alignment.topLeft,
  end: Alignment.bottomRight,
  colors: [customerInk, Color(0xFF36467A)],
);
const customerRadius = 16.0;
const customerControlRadius = 12.0;
const customerContentWidth = 680.0;

int customerCoverCacheWidth(BuildContext context) =>
    (MediaQuery.sizeOf(context).width.clamp(1.0, customerContentWidth) *
            MediaQuery.devicePixelRatioOf(context))
        .ceil();

String moneyLabel(int paise) =>
    '₹${paise % 100 == 0 ? paise ~/ 100 : (paise / 100).toStringAsFixed(2)}';

final _paymentProviderName = RegExp(r'razor[\s_-]*pay', caseSensitive: false);

String customerPaymentError(Object error) {
  final message = accountError(error);
  return _paymentProviderName.hasMatch(message)
      ? 'Could not complete this payment request.'
      : message;
}

String discountLabel(double percent) =>
    '${percent.toStringAsFixed(2).replaceFirst(RegExp(r'0+$'), '').replaceFirst(RegExp(r'\.$'), '')}%';
String dateLabel(BuildContext context, DateTime? date) => date == null
    ? 'Pending'
    : MaterialLocalizations.of(context).formatShortDate(date.toLocal());

Route<void> customerRoute(BuildContext context, Widget page) {
  final theme = Theme.of(context);
  return MaterialPageRoute<void>(
    builder: (_) => Theme(data: theme, child: page),
  );
}

class CustomerPageBody extends StatelessWidget {
  const CustomerPageBody({
    super.key,
    required this.children,
    this.onRefresh,
    this.controller,
  });

  final List<Widget> children;
  final Future<void> Function()? onRefresh;
  final ScrollController? controller;

  @override
  Widget build(BuildContext context) {
    final bottomClearance = SubberryTabNavigation.bottomClearanceOf(context);
    final content = ListView(
      controller: controller,
      physics: const AlwaysScrollableScrollPhysics(),
      keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
      padding: EdgeInsets.fromLTRB(20, 12, 20, 18 + bottomClearance),
      children: children,
    );
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: customerContentWidth),
        child: onRefresh == null
            ? content
            : RefreshIndicator(onRefresh: onRefresh!, child: content),
      ),
    );
  }
}

class CustomerCard extends StatelessWidget {
  const CustomerCard({
    super.key,
    required this.child,
    this.onTap,
    this.padding = const EdgeInsets.all(14),
    this.color = Colors.white,
    this.elevation = 0,
  });

  final Widget child;
  final VoidCallback? onTap;
  final EdgeInsetsGeometry padding;
  final Color color;
  final double elevation;

  @override
  Widget build(BuildContext context) => Card(
    margin: EdgeInsets.zero,
    color: color,
    elevation: elevation,
    shadowColor: customerInk.withValues(alpha: .10),
    surfaceTintColor: Colors.transparent,
    shape: RoundedRectangleBorder(
      borderRadius: BorderRadius.circular(customerRadius),
      side: const BorderSide(color: customerLine),
    ),
    clipBehavior: Clip.antiAlias,
    child: onTap == null
        ? Padding(padding: padding, child: child)
        : InkWell(
            onTap: onTap,
            child: Padding(padding: padding, child: child),
          ),
  );
}

class CustomerAvatar extends StatelessWidget {
  const CustomerAvatar({
    super.key,
    required this.url,
    this.size = 48,
    this.icon = Icons.storefront_outlined,
    this.initials,
  });

  final String url;
  final double size;
  final IconData icon;
  final String? initials;

  @override
  Widget build(BuildContext context) {
    final fallback = Center(
      child: initials == null || initials!.isEmpty
          ? Icon(icon, size: size * .45, color: customerAction)
          : Text(
              initials!,
              style: TextStyle(
                color: customerAction,
                fontSize: size * .33,
                fontWeight: FontWeight.w800,
              ),
            ),
    );
    final uri = Uri.tryParse(url);
    final isPhoto = initials != null;
    final image =
        uri != null &&
        uri.host.isNotEmpty &&
        (uri.scheme == 'https' || uri.scheme == 'http');
    return SizedBox.square(
      dimension: size,
      child: ClipRRect(
        borderRadius: BorderRadius.circular(isPhoto ? size / 2 : 12),
        child: ColoredBox(
          color: customerTint,
          child: image
              ? Padding(
                  padding: EdgeInsets.all(isPhoto ? 0 : 4),
                  child: Image.network(
                    url,
                    cacheWidth: (size * MediaQuery.devicePixelRatioOf(context))
                        .ceil(),
                    fit: isPhoto ? BoxFit.cover : BoxFit.contain,
                    frameBuilder:
                        (context, child, frame, synchronouslyLoaded) =>
                            frame == null && !synchronouslyLoaded
                            ? fallback
                            : child,
                    errorBuilder: (_, _, _) => fallback,
                  ),
                )
              : fallback,
        ),
      ),
    );
  }
}

class CustomerPill extends StatelessWidget {
  const CustomerPill(this.label, {super.key, this.icon, this.muted = false});
  final String label;
  final IconData? icon;
  final bool muted;

  @override
  Widget build(BuildContext context) => Container(
    decoration: BoxDecoration(
      color: muted ? customerSurface : customerTint,
      borderRadius: BorderRadius.circular(8),
    ),
    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 5),
    child: Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        if (icon case final value?) ...[
          Icon(value, size: 14, color: customerAction),
          const SizedBox(width: 5),
        ],
        Flexible(
          child: Text(
            label,
            style: TextStyle(
              fontSize: 11,
              fontWeight: FontWeight.w600,
              color: muted ? customerMuted : customerAction,
            ),
          ),
        ),
      ],
    ),
  );
}

class CustomerMessage extends StatelessWidget {
  const CustomerMessage({
    super.key,
    required this.icon,
    required this.title,
    this.detail,
    this.actionLabel,
    this.onAction,
  });
  final IconData icon;
  final String title;
  final String? detail, actionLabel;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) => CustomerCard(
    padding: const EdgeInsets.all(15),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        CustomerIconTile(icon),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: Theme.of(context).textTheme.titleSmall
                    ?.copyWith(fontWeight: FontWeight.w700),
              ),
              if (detail case final detail?) ...[
                const SizedBox(height: 4),
                Text(
                  detail,
                  style: Theme.of(context).textTheme.bodySmall
                      ?.copyWith(color: customerMuted, height: 1.45),
                ),
              ],
              if (actionLabel case final label?)
                TextButton(
                  onPressed: onAction,
                  style: TextButton.styleFrom(
                    padding: EdgeInsets.zero,
                    alignment: AlignmentDirectional.centerStart,
                  ),
                  child: Text(label),
                ),
            ],
          ),
        ),
      ],
    ),
  );
}

class CustomerIconTile extends StatelessWidget {
  const CustomerIconTile(this.icon, {super.key, this.size = 38});
  final IconData icon;
  final double size;

  @override
  Widget build(BuildContext context) => Container(
    width: size,
    height: size,
    decoration: const BoxDecoration(
      color: customerTint,
      borderRadius: BorderRadius.all(Radius.circular(11)),
    ),
    alignment: Alignment.center,
    child: Icon(icon, color: customerAction, size: size * .52),
  );
}

class CustomerHeader extends StatelessWidget {
  const CustomerHeader(
    this.title, {
    super.key,
    this.action,
    this.section = false,
  });
  final String title;
  final Widget? action;
  final bool section;

  @override
  Widget build(BuildContext context) => Row(
    children: [
      Expanded(
        child: Semantics(
          header: true,
          child: Text(
            title,
            style:
                (section
                        ? Theme.of(context).textTheme.titleLarge
                        : Theme.of(context).textTheme.headlineMedium)
                    ?.copyWith(
                      fontWeight: FontWeight.w800,
                      letterSpacing: section ? -.45 : -.9,
                      height: 1.13,
                    ),
          ),
        ),
      ),
      if (action case final action?) ...[const SizedBox(width: 8), action],
    ],
  );
}

class CustomerSearchField extends StatelessWidget {
  const CustomerSearchField({
    super.key,
    required this.hint,
    required this.onChanged,
    this.controller,
    this.onClear,
  });
  final String hint;
  final ValueChanged<String> onChanged;
  final TextEditingController? controller;
  final VoidCallback? onClear;

  @override
  Widget build(BuildContext context) => TextField(
    controller: controller,
    onChanged: onChanged,
    textInputAction: TextInputAction.search,
    style: Theme.of(context).textTheme.bodyMedium,
    decoration: InputDecoration(
      hintText: hint,
      prefixIcon: const Icon(
        Icons.search_rounded,
        size: 20,
        color: customerMuted,
      ),
      enabledBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(30)),
        borderSide: BorderSide(color: customerLine),
      ),
      focusedBorder: const OutlineInputBorder(
        borderRadius: BorderRadius.all(Radius.circular(30)),
        borderSide: BorderSide(color: customerInk),
      ),
      suffixIcon: onClear == null
          ? null
          : IconButton(
              tooltip: 'Clear search',
              onPressed: onClear,
              icon: const Icon(Icons.close_rounded, size: 18),
            ),
    ),
  );
}

class CustomerChoice<T> extends StatelessWidget {
  const CustomerChoice({
    super.key,
    required this.value,
    required this.selected,
    required this.label,
    required this.onSelected,
  });
  final T value, selected;
  final String label;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => ChoiceChip(
    label: Text(label),
    selected: value == selected,
    onSelected: (_) => onSelected(value),
    showCheckmark: false,
    backgroundColor: Colors.white,
    selectedColor: customerInk,
    labelStyle: TextStyle(
      color: value == selected ? Colors.white : customerInk,
      fontWeight: FontWeight.w600,
      fontSize: 12,
    ),
    side: BorderSide(color: value == selected ? customerInk : customerLine),
    shape: const StadiumBorder(),
    padding: const EdgeInsets.all(8),
  );
}

class CustomerSegments<T> extends StatelessWidget {
  const CustomerSegments({
    super.key,
    required this.options,
    required this.selected,
    required this.onSelected,
  });

  final List<(T, String)> options;
  final T selected;
  final ValueChanged<T> onSelected;

  @override
  Widget build(BuildContext context) => Material(
    color: customerTint,
    borderRadius: BorderRadius.circular(customerControlRadius),
    child: Padding(
      padding: const EdgeInsets.all(4),
      child: IntrinsicHeight(
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            for (final (value, label) in options)
              Expanded(
                child: Semantics(
                  selected: value == selected,
                  button: true,
                  child: Material(
                    animationDuration: const Duration(milliseconds: 160),
                    color: value == selected
                        ? Colors.white
                        : Colors.transparent,
                    borderRadius: BorderRadius.circular(8),
                    child: InkWell(
                      onTap: () => onSelected(value),
                      borderRadius: BorderRadius.circular(8),
                      child: ConstrainedBox(
                        constraints: const BoxConstraints(minHeight: 44),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(
                            horizontal: 4,
                            vertical: 6,
                          ),
                          child: Center(
                            child: Text(
                              label,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                fontSize: 11,
                                height: 1.2,
                                fontWeight: value == selected
                                    ? FontWeight.w700
                                    : FontWeight.w600,
                                color: value == selected
                                    ? customerAction
                                    : customerMuted,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}

IconData customerCategoryIcon(String category) =>
    businessCategories
        .where(
          (value) => value.name.toLowerCase() == category.trim().toLowerCase(),
        )
        .firstOrNull
        ?.icon ??
    Icons.storefront_outlined;

class CustomerDiscountPanel extends StatelessWidget {
  const CustomerDiscountPanel({super.key, required this.child, this.onTap});
  final Widget child;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
    clipBehavior: Clip.antiAlias,
    borderRadius: BorderRadius.circular(customerRadius),
    child: Ink(
      decoration: const BoxDecoration(gradient: customerGradient),
      child: InkWell(
        onTap: onTap,
        child: Padding(padding: const EdgeInsets.all(15), child: child),
      ),
    ),
  );
}

class CustomerBusinessCard extends StatelessWidget {
  const CustomerBusinessCard({
    super.key,
    required this.business,
    required this.hasMembership,
    required this.onTap,
  });

  final CustomerBusiness business;
  final bool hasMembership;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final plan = business.plans.firstOrNull;
    final metadata = [
      business.category,
      business.location,
    ].where((value) => value.isNotEmpty).join(' · ');
    return CustomerCard(
      onTap: onTap,
      child: LayoutBuilder(
        builder: (context, constraints) => Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            CustomerAvatar(
              size: 44,
              url: business.logo,
              icon: customerCategoryIcon(business.category),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    business.name,
                    maxLines: 2,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  if (metadata.isNotEmpty) ...[
                    const SizedBox(height: 3),
                    Text(
                      metadata,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: customerMuted,
                        fontSize: 12,
                      ),
                    ),
                  ],
                  if (hasMembership) ...[
                    const SizedBox(height: 6),
                    const CustomerPill('Member', icon: Icons.check_rounded),
                  ],
                ],
              ),
            ),
            if (plan != null) ...[
              const SizedBox(width: 10),
              ConstrainedBox(
                constraints: BoxConstraints(
                  maxWidth: constraints.maxWidth * .34,
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  spacing: 3,
                  children: [
                    Text(
                      customerPlanPrice(plan),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        fontSize: 13,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      customerPlanDiscount(plan),
                      textAlign: TextAlign.end,
                      style: const TextStyle(
                        color: customerSuccess,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}

String customerPlanPrice(CustomerPlan plan) {
  final fee = moneyLabel(plan.pricePaise);
  return switch (plan.validity) {
    '' => fee,
    '1 year' => '$fee / yr',
    final validity => '$fee / $validity',
  };
}

String customerPlanDiscount(CustomerPlan plan) {
  final maximum = discountLabel(plan.maximumDiscount);
  return plan.startingDiscount == plan.maximumDiscount
      ? maximum
      : '${discountLabel(plan.startingDiscount)}–$maximum';
}

class CustomerSheet extends StatelessWidget {
  const CustomerSheet({super.key, required this.title, required this.children});

  final String title;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => Padding(
    padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
    child: SafeArea(
      top: false,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                Expanded(
                  child: Semantics(
                    header: true,
                    child: Text(
                      title,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                ),
                IconButton(
                  tooltip: 'Close',
                  onPressed: () => Navigator.pop(context),
                  icon: const Icon(Icons.close_rounded),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Flexible(
              child: SingleChildScrollView(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: children,
                ),
              ),
            ),
          ],
        ),
      ),
    ),
  );
}

class CustomerLabelValue extends StatelessWidget {
  const CustomerLabelValue(this.label, this.value, {super.key});
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 5),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(label, style: const TextStyle(color: customerMuted)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.right,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

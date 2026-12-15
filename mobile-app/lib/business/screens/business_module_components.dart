import 'package:flutter/material.dart';

import '../../loading_ui.dart';
import '../../subberry_mark.dart';
import '../design/subberry_theme.dart';
import '../services/firestore_repository.dart';

class BusinessDataFreshness extends StatelessWidget {
  const BusinessDataFreshness({super.key, required this.sources});

  final List<List<FirestoreDocument>?> sources;

  @override
  Widget build(BuildContext context) {
    final cached = sources
        .whereType<BusinessRecords>()
        .where((source) => source.isFromCache)
        .toList();
    if (cached.isEmpty) return const SizedBox.shrink();
    final times =
        cached.map((source) => source.lastSynced).whereType<DateTime>().toList()
          ..sort();
    final oldest = times.length == cached.length ? times.first.toLocal() : null;
    final time = oldest == null
        ? 'Last synced time unavailable'
        : 'Last synced ${formatBusinessDate(oldest)}, ${MaterialLocalizations.of(context).formatTimeOfDay(TimeOfDay.fromDateTime(oldest))}';
    final text =
        cached.any((source) => BusinessRecords.totalsSource(source) != null)
        ? 'Showing saved data · $time'
        : 'Waiting for Firebase · No saved totals';
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: Text(text, style: Theme.of(context).textTheme.bodySmall),
    );
  }
}

Future<bool> confirmBusinessChanges(
  BuildContext context, {
  required String title,
  required String consequence,
  required List<String> changedFields,
}) async {
  final confirmed = await showDialog<bool>(
    context: context,
    builder: (context) => AlertDialog(
      title: Text(title),
      scrollable: true,
      content: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(consequence),
          const SizedBox(height: 16),
          const Text('Changed fields'),
          for (final field in changedFields)
            Padding(
              padding: const EdgeInsets.only(top: 4),
              child: Text('• $field'),
            ),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context, false),
          child: const Text('Keep editing'),
        ),
        FilledButton(
          onPressed: () => Navigator.pop(context, true),
          child: const Text('Confirm and submit'),
        ),
      ],
    ),
  );
  return confirmed == true;
}

class BusinessWorkspaceHeader extends StatelessWidget {
  const BusinessWorkspaceHeader({
    super.key,
    required this.onOpenProfile,
    required this.onVerificationNotices,
    required this.unreadNotices,
  });

  final VoidCallback onOpenProfile;
  final VoidCallback? onVerificationNotices;
  final int unreadNotices;

  @override
  Widget build(BuildContext context) => ConstrainedBox(
    constraints: const BoxConstraints(maxWidth: SubberryStyles.contentWidth),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: SubberryStyles.pageInset),
      child: ConstrainedBox(
        constraints: const BoxConstraints(minHeight: 60),
        child: Row(
          children: [
            ExcludeSemantics(
              child: Container(
                width: 30,
                height: 30,
                padding: const EdgeInsets.all(5),
                decoration: BoxDecoration(
                  color: SubberryColors.accent,
                  borderRadius: BorderRadius.circular(7),
                ),
                child: const FittedBox(
                  child: SubberryMark(
                    lightColor: Colors.white,
                    darkColor: SubberryColors.ink,
                  ),
                ),
              ),
            ),
            const SizedBox(width: 9),
            Expanded(
              child: Text(
                'Subberry',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            if (onVerificationNotices != null)
              IconButton(
                tooltip: 'Verification notifications',
                onPressed: onVerificationNotices,
                color: SubberryColors.ink,
                icon: Badge.count(
                  count: unreadNotices,
                  isLabelVisible: unreadNotices > 0,
                  backgroundColor: SubberryColors.accent,
                  textColor: SubberryColors.ink,
                  child: const Icon(Icons.notifications_outlined),
                ),
              ),
            IconButton(
              tooltip: 'Profile',
              onPressed: onOpenProfile,
              color: SubberryColors.ink,
              icon: const Icon(Icons.person_outline_rounded),
            ),
          ],
        ),
      ),
    ),
  );
}

class BusinessPageBody extends StatelessWidget {
  const BusinessPageBody({super.key, this.scrollKey, required this.children});

  final Key? scrollKey;
  final List<Widget> children;

  @override
  Widget build(BuildContext context) => SingleChildScrollView(
    key: scrollKey,
    physics: const BouncingScrollPhysics(),
    keyboardDismissBehavior: ScrollViewKeyboardDismissBehavior.onDrag,
    child: Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(
          maxWidth: SubberryStyles.contentWidth,
        ),
        child: Padding(
          padding: const EdgeInsets.fromLTRB(20, 8, 20, 28),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: children,
          ),
        ),
      ),
    ),
  );
}

class BusinessDetailSheet extends StatelessWidget {
  const BusinessDetailSheet({
    super.key,
    required this.title,
    required this.child,
  });

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) => SafeArea(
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
                child: Text(
                  title,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                tooltip: 'Close',
                onPressed: () => Navigator.of(context).pop(),
                icon: const Icon(Icons.close_rounded),
              ),
            ],
          ),
          const Divider(height: 1),
          const SizedBox(height: 8),
          Flexible(child: child),
        ],
      ),
    ),
  );
}

class BusinessDetailRow extends StatelessWidget {
  const BusinessDetailRow(this.label, this.value, {super.key});

  final String label;
  final String value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsets.symmetric(vertical: 10),
    child: Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Text(
            label,
            style: const TextStyle(color: SubberryColors.muted),
          ),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Text(
            value,
            textAlign: TextAlign.end,
            style: const TextStyle(fontWeight: FontWeight.w600),
          ),
        ),
      ],
    ),
  );
}

String formatBusinessCurrency(num value) {
  final rounded = value.round();
  final sign = rounded < 0 ? '−' : '';
  final digits = rounded.abs().toString();
  if (digits.length <= 3) return '₹$sign$digits';

  final lastThree = digits.substring(digits.length - 3);
  var leading = digits.substring(0, digits.length - 3);
  final groups = <String>[];
  while (leading.length > 2) {
    groups.insert(0, leading.substring(leading.length - 2));
    leading = leading.substring(0, leading.length - 2);
  }
  groups.insert(0, leading);
  return '₹$sign${groups.join(',')},$lastThree';
}

String formatBusinessPaise(int paise) {
  final absolute = paise.abs();
  final rupees = formatBusinessCurrency(absolute ~/ 100);
  final remainder = absolute % 100;
  final sign = paise < 0 ? '−' : '';
  final fraction = remainder == 0
      ? ''
      : '.${remainder.toString().padLeft(2, '0')}';
  return '₹$sign${rupees.substring(1)}$fraction';
}

String formatBusinessDate(DateTime date) {
  const months = [
    'Jan',
    'Feb',
    'Mar',
    'Apr',
    'May',
    'Jun',
    'Jul',
    'Aug',
    'Sep',
    'Oct',
    'Nov',
    'Dec',
  ];
  return '${date.day.toString().padLeft(2, '0')} '
      '${months[date.month - 1]} ${date.year}';
}

class BusinessPageHeader extends StatelessWidget {
  const BusinessPageHeader({
    super.key,
    required this.title,
    this.subtitle,
    this.onSwitchToCustomer,
    this.actions = const [],
    this.onBack,
  });

  final String title;
  final String? subtitle;
  final VoidCallback? onSwitchToCustomer;
  final List<Widget> actions;
  final VoidCallback? onBack;

  @override
  Widget build(BuildContext context) {
    final textTheme = Theme.of(context).textTheme;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            if (onBack != null) BackButton(onPressed: onBack),
            Expanded(child: Text(title, style: textTheme.headlineMedium)),
            ...actions,
          ],
        ),
        if (subtitle case final subtitle?) ...[
          const SizedBox(height: 4),
          Text(subtitle, style: textTheme.bodyMedium),
        ],
      ],
    );
  }
}

class BusinessMetric {
  const BusinessMetric(this.label, this.value, this.icon, {this.note});

  final String label;
  final String value;
  final IconData icon;
  final String? note;
}

class BusinessMetricGrid extends StatelessWidget {
  const BusinessMetricGrid({
    super.key,
    required this.metrics,
    this.loadingLabel,
  });

  final List<BusinessMetric> metrics;
  final String? loadingLabel;

  @override
  Widget build(BuildContext context) {
    final grid = LayoutBuilder(
      builder: (context, constraints) {
        final columns = constraints.maxWidth >= 540 ? 3 : 2;
        final width = (constraints.maxWidth - 10 * (columns - 1)) / columns;
        return Wrap(
          spacing: 10,
          runSpacing: 10,
          children: [
            for (final metric in metrics)
              SizedBox(
                width: width,
                child: Container(
                  constraints: const BoxConstraints(minHeight: 103),
                  padding: const EdgeInsets.all(13),
                  decoration: SubberryStyles.card,
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Row(
                        children: [
                          Icon(
                            metric.icon,
                            color: SubberryColors.action,
                            size: 18,
                          ),
                          const Spacer(),
                          if (metric.note != null)
                            Text(
                              metric.note!,
                              style: const TextStyle(
                                color: SubberryColors.muted,
                                fontSize: 9,
                              ),
                            ),
                        ],
                      ),
                      const SizedBox(height: 10),
                      if (loadingLabel != null)
                        const SkeletonBlock(width: 48, height: 24)
                      else
                        Text(
                          metric.value,
                          style: const TextStyle(
                            color: SubberryColors.ink,
                            fontSize: 20,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      const SizedBox(height: 3),
                      Text(
                        metric.label,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style: const TextStyle(
                          color: SubberryColors.muted,
                          fontSize: 10,
                          height: 1.25,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
          ],
        );
      },
    );
    return loadingLabel == null
        ? grid
        : LoadingSkeleton(label: loadingLabel!, child: grid);
  }
}

class BusinessSectionHeading extends StatelessWidget {
  const BusinessSectionHeading({
    super.key,
    required this.title,
    this.subtitle,
    this.action,
    this.onAction,
  });

  final String title;
  final String? subtitle;
  final String? action;
  final VoidCallback? onAction;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title.toUpperCase(),
                semanticsLabel: title,
                style: const TextStyle(
                  color: SubberryColors.muted,
                  fontSize: 13,
                  fontWeight: FontWeight.w700,
                  letterSpacing: .4,
                ),
              ),
              if (subtitle != null) ...[
                const SizedBox(height: 3),
                Text(
                  subtitle!,
                  style: const TextStyle(
                    color: SubberryColors.muted,
                    fontSize: 11,
                  ),
                ),
              ],
            ],
          ),
        ),
        if (action != null)
          TextButton.icon(
            onPressed: onAction,
            icon: const Icon(Icons.edit_outlined, size: 15),
            label: Text(action!),
            style: TextButton.styleFrom(
              foregroundColor: SubberryColors.action,
              padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 4),
            ),
          ),
      ],
    );
  }
}

class BusinessStatusBadge extends StatelessWidget {
  const BusinessStatusBadge({
    super.key,
    required this.label,
    this.expiringSoon = false,
  });

  final String label;
  final bool expiringSoon;

  @override
  Widget build(BuildContext context) {
    final normalized = label.toLowerCase();
    final positive =
        normalized == 'active' ||
        normalized == 'available' ||
        normalized == 'approved' ||
        normalized == 'verified' ||
        normalized == 'published' ||
        normalized.contains('success') ||
        normalized.contains('completed');

    final negative = normalized == 'rejected';
    final pending = normalized == 'pending' || normalized == 'draft';
    final (background, foreground) = switch ((
      expiringSoon,
      positive,
      negative,
      pending,
    )) {
      (true, _, _, _) => (SubberryColors.expiringSoon, const Color(0xFF92400E)),
      (_, true, _, _) => (
        SubberryColors.successSurface,
        SubberryColors.success,
      ),
      (_, _, true, _) => (SubberryColors.errorSurface, SubberryColors.error),
      (_, _, _, true) => (SubberryColors.selection, SubberryColors.ink),
      _ => (SubberryColors.surface, SubberryColors.muted),
    };
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 5),
      decoration: BoxDecoration(
        color: background,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Text(
        label,
        style: TextStyle(
          color: foreground,
          fontSize: 12,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}

class BusinessEmptyState extends StatelessWidget {
  const BusinessEmptyState({
    super.key,
    required this.title,
    required this.message,
  });

  final String title;
  final String message;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(22),
      decoration: BoxDecoration(
        color: SubberryColors.paper,
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: SubberryColors.line),
      ),
      child: Column(
        children: [
          const Icon(
            Icons.search_off_rounded,
            color: SubberryColors.action,
            size: 27,
          ),
          const SizedBox(height: 8),
          Text(title, style: Theme.of(context).textTheme.titleMedium),
          const SizedBox(height: 4),
          Text(
            message,
            textAlign: TextAlign.center,
            style: const TextStyle(
              color: SubberryColors.muted,
              fontSize: 11,
              height: 1.4,
            ),
          ),
        ],
      ),
    );
  }
}

InputDecoration businessInputDecoration(
  String label, {
  String? hint,
  Widget? prefixIcon,
}) => InputDecoration(
  labelText: label,
  hintText: hint,
  prefixIcon: prefixIcon,
  isDense: true,
);

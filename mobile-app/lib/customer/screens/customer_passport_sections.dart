import 'package:flutter/material.dart';

import '../../core/membership_rewards.dart';
import '../../membership_reward_presentation.dart' show spendRewardsLabel;
import '../models/customer_membership.dart';
import '../models/customer_passport_progress.dart';
import 'customer_components.dart';
import 'customer_tier_style.dart';
import 'customer_wallet_card.dart';

const _steps = MembershipRewards.steps;
const _caption = TextStyle(color: customerMuted, fontSize: 13, height: 1.25);
const _label = TextStyle(
  color: customerMuted,
  fontSize: 12,
  fontWeight: FontWeight.w700,
);
const _headline = TextStyle(
  color: customerInk,
  fontSize: 18,
  fontWeight: FontWeight.w800,
  height: 1.15,
);

class PassportDiscountSummary extends StatelessWidget {
  const PassportDiscountSummary({
    super.key,
    required this.membership,
    required this.now,
  });

  final CustomerMembership membership;
  final DateTime now;

  @override
  Widget build(BuildContext context) {
    final active = membership.isActiveAt(now);
    final tier = passportTier(membership, now);
    final expiry = membership.expiry;
    final caption = active ? 'Your discount today' : membership.statusAt(now);
    return _PassportCard(
      tier: tier,
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 7,
        children: [
          _PassportPill(
            label: '${membership.businessName} · ${passportTierNames[tier]}'
                .toUpperCase(),
            color: customerInk,
            surface: Colors.white.withValues(alpha: .38),
          ),
          Text(
            discountLabel(membership.discountAt(now)),
            style: _headline.copyWith(
              color: customerInk,
              fontSize: 46,
              height: 1.05,
            ),
          ),
          Text(
            expiry == null
                ? caption
                : '$caption · expires ${dateLabel(context, expiry)}',
            style: _caption.copyWith(color: customerInk),
          ),
        ],
      ),
    );
  }
}

class PassportSpendRewards extends StatelessWidget {
  const PassportSpendRewards({super.key, required this.progress});
  final CustomerPassportProgress? progress;

  void _openCheckpoint(
    BuildContext context,
    CustomerPassportProgress progress,
    int checkpoint,
    bool open,
  ) {
    final rewards = progress.rewards;
    final requiredSpend = rewards.checkpointThreshold(checkpoint);
    final gain = rewards.discount(1, 0);
    final status = checkpoint <= progress.spendLevel
        ? 'Completed'
        : open && checkpoint == progress.nextSpendLevel
        ? 'Upcoming'
        : 'Locked';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              CustomerHeader('Spend checkpoint $checkpoint', section: true),
              const SizedBox(height: 8),
              CustomerLabelValue('Status', status),
              CustomerLabelValue(
                'Required verified spend',
                moneyLabel(requiredSpend),
              ),
              CustomerLabelValue(
                'Remaining spend',
                moneyLabel(
                  (requiredSpend - progress.spending).clamp(0, requiredSpend),
                ),
              ),
              CustomerLabelValue(
                'Additional discount',
                '+${discountLabel(gain)}',
              ),
              CustomerLabelValue(
                'Total spend contribution',
                discountLabel(rewards.discount(checkpoint, 0)),
              ),
              const Text(
                'An unlocked discount applies to future eligible bills.',
              ),
              const SizedBox(height: 8),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    if (progress == null) {
      return const _RewardCard(
        title: spendRewardsLabel,
        unavailable: 'No annual spending target for this purchase.',
      );
    }
    final open =
        progress.membership.isActiveAt(progress.now) && progress.month != null;
    final next = progress.nextSpendLevel;
    final spent = passportMoneyLabel(context, progress.spending);
    final targetPaise = next == null
        ? progress.rewards.annualSpendingTargetPaise
        : progress.rewards.checkpointThreshold(next);
    final target = passportMoneyLabel(context, targetPaise);
    final reward = discountLabel(progress.rewards.discount(1, 0));
    return _RewardCard(
      title: spendRewardsLabel,
      trailing: '$spent of $target',
      headline: next == null
          ? 'Spending goal reached'
          : progress.rewards.totalValueWeight == 0
          ? 'Earn discounts through your streak'
          : !open
          ? 'Spending rewards are closed'
          : 'Spend ${passportMoneyLabel(context, progress.remainingSpend)} more for +$reward off',
      track: PassportCheckpointTrack(
        label: 'Spend Rewards next milestone',
        position: progress.spending / targetPaise,
        completed: progress.spendLevel,
        hasUpcoming: open,
        onCheckpoint: (checkpoint) =>
            _openCheckpoint(context, progress, checkpoint, open),
      ),
    );
  }
}

class PassportLoyaltyStreak extends StatelessWidget {
  const PassportLoyaltyStreak({super.key, required this.progress});
  final CustomerPassportProgress? progress;

  void _openCheckpoint(
    BuildContext context,
    CustomerPassportProgress progress,
    int checkpoint,
  ) {
    final status = checkpoint <= progress.loyaltyLevel
        ? 'Completed'
        : progress.nextEligibleVisit != null &&
              checkpoint == progress.loyaltyLevel + 1
        ? 'Upcoming'
        : 'Locked';
    showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      builder: (context) => SafeArea(
        child: SingleChildScrollView(
          padding: const EdgeInsets.all(20),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            spacing: 8,
            children: [
              CustomerHeader('Streak milestone $checkpoint', section: true),
              CustomerLabelValue('Status', status),
              CustomerLabelValue('Required streak level', '$checkpoint'),
              CustomerLabelValue(
                'Total streak discount',
                discountLabel(progress.rewards.discount(0, checkpoint)),
              ),
              Text(
                progress.membership.loyaltyCalendarMonths
                    ? 'One qualifying bill paid through Subberry counts each calendar month.'
                    : 'One qualifying bill paid through Subberry counts each membership month.',
              ),
              if (progress.willLoseLoyalty)
                const Text('Missing a month reduces your streak by one month.'),
              if (progress.monthEnd case final end?)
                Text(
                  'Current month ends ${_dateTime(context, progress, end)}.',
                ),
              TextButton(
                onPressed: () => Navigator.pop(context),
                child: const Text('Close'),
              ),
            ],
          ),
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    if (progress == null) {
      return const _RewardCard(
        title: 'Monthly Streak',
        unavailable: 'No monthly checkpoints for this purchase.',
      );
    }
    final level = progress.loyaltyLevel;
    final end = progress.monthEnd;
    final nextVisit = progress.nextEligibleVisit;
    final visitComplete = end != null && progress.visitedThisMonth;
    return _RewardCard(
      title: 'Monthly Streak',
      trailing: '+${discountLabel(progress.loyaltyDiscount)}',
      highlightTrailing: true,
      headline: '$level ${level == 1 ? 'month' : 'months'} in your streak',
      track: PassportCheckpointTrack(
        label: 'Monthly Streak',
        position: level / _steps,
        completed: level,
        hasUpcoming: nextVisit != null,
        showProgress: false,
        onCheckpoint: (checkpoint) =>
            _openCheckpoint(context, progress, checkpoint),
      ),
      note: level == _steps && !visitComplete
          ? 'Maximum loyalty level reached'
          : end == null
          ? 'Loyalty rewards are closed'
          : nextVisit == null
          ? 'No more monthly streak credits available'
          : visitComplete
          ? 'Next bill counts from ${_shortDate(context, progress, nextVisit)}'
          : 'Pay a bill before ${_shortDate(context, progress, end)}',
      highlightNote: visitComplete,
    );
  }

  DateTime _displayDate(CustomerPassportProgress progress, DateTime date) =>
      progress.membership.loyaltyCalendarMonths
      ? date.toUtc().add(const Duration(hours: 5, minutes: 30))
      : date.toLocal();

  String _shortDate(
    BuildContext context,
    CustomerPassportProgress progress,
    DateTime date,
  ) =>
      MaterialLocalizations.of(context)
          .formatShortMonthDay(_displayDate(progress, date));

  String _dateTime(
    BuildContext context,
    CustomerPassportProgress progress,
    DateTime date,
  ) {
    final local = _displayDate(progress, date);
    final labels = MaterialLocalizations.of(context);
    final time = labels.formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${labels.formatShortDate(local)} at $time${progress.membership.loyaltyCalendarMonths ? ' IST' : ''}';
  }
}

class PassportNextOpportunity extends StatelessWidget {
  const PassportNextOpportunity({
    super.key,
    required this.progress,
    required this.planMaximumDiscount,
  });

  final CustomerPassportProgress? progress;
  final double planMaximumDiscount;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    final opportunity = progress?.opportunity;
    final atMaximum =
        progress != null &&
        progress.discount >= MembershipRewards.maximumDiscount;
    final lastTier = passportTierNames.length - 1;
    final goalTier = progress == null
        ? null
        : (progress.tier + 1).clamp(0, lastTier);
    final title = progress == null
        ? 'Plan benefits'
        : atMaximum
        ? 'Platinum complete'
        : progress.tier == lastTier
        ? 'Reach the full Platinum discount'
        : 'Reach ${passportTierNames[goalTier!]}';

    final String detail;
    if (progress == null) {
      detail = 'Maximum discount ${discountLabel(planMaximumDiscount)}';
    } else if (atMaximum) {
      detail =
          'Maximum discount unlocked · ${discountLabel(progress.discount)} off';
    } else if (!progress.membership.isActiveAt(progress.now)) {
      detail = 'This membership is closed for new rewards.';
    } else if (opportunity == null) {
      detail = progress.month == null
          ? 'The annual reward window is unavailable.'
          : '${discountLabel(progress.goalDiscount)} is out of reach with the checkpoints left.';
    } else {
      final actions = [
        if (opportunity.spendPaise > 0)
          '${passportMoneyLabel(context, opportunity.spendPaise)} more to spend',
        if (opportunity.visits > 0)
          '${opportunity.visits} more qualifying ${opportunity.visits == 1 ? 'month' : 'months'}',
      ];
      detail = actions.join(' · ');
    }
    return _PassportCard(
      tier: goalTier,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 8,
        children: [
          Text(
            'NEXT GOAL',
            style: _label.copyWith(
              color: goalTier == null ? customerMuted : customerInk,
            ),
          ),
          Text(title, style: _headline.copyWith(fontSize: 20)),
          if (opportunity != null)
            Text(
              '${discountLabel(opportunity.discount)} total discount',
              style: _label.copyWith(color: customerInk),
            ),
          Text(
            detail,
            style: _caption.copyWith(
              color: goalTier == null ? customerMuted : customerInk,
            ),
          ),
          if (progress != null && opportunity != null) ...[
            LinearProgressIndicator(
              semanticsLabel:
                  'Progress toward ${discountLabel(progress.goalDiscount)}',
              value: (progress.discount / progress.goalDiscount).clamp(
                0.0,
                1.0,
              ),
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              color: customerAction,
              backgroundColor: Colors.white.withValues(alpha: .42),
            ),
          ],
        ],
      ),
    );
  }
}

class _PassportCard extends StatelessWidget {
  const _PassportCard({required this.child, this.tier});

  final Widget child;
  final int? tier;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: Colors.white,
      borderRadius: BorderRadius.circular(customerRadius),
      gradient: tier == null ? null : customerTierStyles[tier!].gradient,
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 13),
      child: child,
    ),
  );
}

class _RewardCard extends StatelessWidget {
  const _RewardCard({
    required this.title,
    this.trailing,
    this.highlightTrailing = false,
    this.headline,
    this.track,
    this.note,
    this.highlightNote = false,
    this.unavailable,
  });

  final String title;
  final String? trailing, headline, note, unavailable;
  final bool highlightTrailing, highlightNote;
  final Widget? track;

  @override
  Widget build(BuildContext context) => _PassportCard(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Expanded(child: Text(title.toUpperCase(), style: _label)),
            if (trailing case final text?) ...[
              const SizedBox(width: 8),
              Flexible(
                child: Align(
                  alignment: AlignmentDirectional.topEnd,
                  child: highlightTrailing
                      ? _PassportPill(
                          label: text,
                          color: customerInk,
                          surface: customerTint,
                        )
                      : Text(text, textAlign: TextAlign.end, style: _label),
                ),
              ),
            ],
          ],
        ),
        if (unavailable case final text?) ...[
          const SizedBox(height: 4),
          Text(text, style: _caption),
        ],
        if (headline case final text?) Text(text, style: _headline),
        if (track case final progress?) ...[
          const SizedBox(height: 7),
          progress,
        ],
        if (note case final text?) ...[
          const SizedBox(height: 6),
          if (highlightNote)
            Align(
              alignment: AlignmentDirectional.centerStart,
              child: _PassportPill(
                label: text,
                color: customerAction,
                surface: customerTint,
              ),
            )
          else
            Text(text, style: _label.copyWith(color: customerInk)),
        ],
      ],
    ),
  );
}

class _PassportPill extends StatelessWidget {
  const _PassportPill({
    required this.label,
    required this.color,
    required this.surface,
  });

  final String label;
  final Color color, surface;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: surface,
      borderRadius: BorderRadius.circular(20),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 4),
      child: Text(label, style: _label.copyWith(color: color)),
    ),
  );
}

class PassportCheckpointTrack extends StatelessWidget {
  const PassportCheckpointTrack({
    super.key,
    required this.label,
    required this.position,
    required this.completed,
    this.count = _steps,
    this.hasUpcoming = true,
    this.onCheckpoint,
    this.showProgress = true,
  });

  final String label;
  final double position;
  final int completed, count;
  final bool hasUpcoming;
  final ValueChanged<int>? onCheckpoint;
  final bool showProgress;

  @override
  Widget build(BuildContext context) {
    const columns = 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (showProgress)
          TweenAnimationBuilder<double>(
            duration: MediaQuery.disableAnimationsOf(context)
                ? Duration.zero
                : passportMotion,
            curve: Curves.easeOutCubic,
            tween: Tween(end: position.clamp(0.0, 1.0)),
            builder: (context, value, _) => LinearProgressIndicator(
              semanticsLabel: label,
              value: value,
              minHeight: 6,
              borderRadius: BorderRadius.circular(4),
              color: customerAction,
              backgroundColor: customerLine,
            ),
          ),
        if (showProgress) const SizedBox(height: 4),
        for (var rowStart = 1; rowStart <= count; rowStart += columns)
          Row(
            children: [
              for (var index = rowStart; index < rowStart + columns; index++)
                Expanded(
                  child: index <= count ? _checkpoint(index) : const SizedBox(),
                ),
            ],
          ),
      ],
    );
  }

  Widget _checkpoint(int index) {
    final done = index <= completed;
    final upcoming = hasUpcoming && index == completed + 1;
    final status = done
        ? 'Completed'
        : upcoming
        ? 'Upcoming'
        : 'Locked';
    final onTap = onCheckpoint == null ? null : () => onCheckpoint!(index);
    return Semantics(
      container: true,
      label: 'Checkpoint $index, $status',
      button: onTap != null,
      excludeSemantics: true,
      onTap: onTap,
      child: Material(
        type: MaterialType.transparency,
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(18),
          child: SizedBox(
            height: 42,
            child: Center(
              child: SizedBox.square(
                dimension: 31,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done ? customerAction : customerTint,
                    border: upcoming
                        ? Border.all(color: customerAction, width: 1.4)
                        : null,
                  ),
                  child: Center(
                    child: Icon(
                      done ? Icons.check_rounded : Icons.lock_rounded,
                      color: done
                          ? Colors.white
                          : upcoming
                          ? customerAction
                          : customerMuted,
                      size: 15,
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

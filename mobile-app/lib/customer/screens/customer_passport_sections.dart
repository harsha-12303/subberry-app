import 'package:flutter/material.dart';

import '../../core/membership_rewards.dart';
import '../../membership_reward_presentation.dart';
import '../models/customer_membership.dart';
import '../models/customer_passport_progress.dart';
import 'customer_components.dart';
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
  fontSize: 22,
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
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 4,
        children: [
          Text(
            '${membership.businessName} · ${passportTierNames[tier]}'
                .toUpperCase(),
            style: _label.copyWith(color: passportTierMetals[tier]),
          ),
          Text(
            discountLabel(membership.discountAt(now)),
            style: _headline.copyWith(fontSize: 44, height: 1.05),
          ),
          Text(
            expiry == null
                ? caption
                : '$caption · valid until ${dateLabel(context, expiry)}',
            style: _caption,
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
                'Required eligible spend',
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
    final target = passportMoneyLabel(
      context,
      progress.rewards.annualSpendingTargetPaise,
    );
    final reward = discountLabel(progress.rewards.discount(1, 0));
    return _RewardCard(
      title: spendRewardsLabel,
      trailing: '$spent of $target spent',
      headline: '${progress.spendLevel} of $_steps rewards earned',
      track: PassportCheckpointTrack(
        label: 'Spend Rewards annual target',
        position: progress.spendPosition,
        completed: progress.spendLevel,
        hasUpcoming: open,
        onCheckpoint: (checkpoint) =>
            _openCheckpoint(context, progress, checkpoint, open),
      ),
      note: next == null
          ? 'Annual spending target reached'
          : !open
          ? 'Spending rewards are closed'
          : 'Next: spend ${passportMoneyLabel(context, progress.remainingSpend)} more for +$reward',
    );
  }
}

class PassportLoyaltyStreak extends StatelessWidget {
  const PassportLoyaltyStreak({super.key, required this.progress});
  final CustomerPassportProgress? progress;

  @override
  Widget build(BuildContext context) {
    final progress = this.progress;
    if (progress == null) {
      return const _RewardCard(
        title: loyaltyStreakLabel,
        unavailable: 'No monthly checkpoints for this purchase.',
      );
    }
    final level = progress.loyaltyLevel;
    final end = progress.monthEnd;
    final nextVisit = progress.nextEligibleVisit;
    final days = end == null
        ? null
        : (end.difference(progress.now).inMicroseconds /
                  Duration.microsecondsPerDay)
              .ceil();
    final visitComplete = end != null && progress.visitedThisMonth;
    final timeLeft = days == null
        ? ''
        : ' · $days ${days == 1 ? 'day' : 'days'} left';
    return _RewardCard(
      title: loyaltyStreakLabel,
      trailing: '+${discountLabel(progress.loyaltyDiscount)}',
      highlightTrailing: true,
      headline: '$level of $_steps visits',
      track: PassportCheckpointTrack(
        label: loyaltyStreakLabel,
        position: level / _steps,
        completed: level,
        hasUpcoming: nextVisit != null,
      ),
      note: visitComplete
          ? 'Monthly visit complete'
          : level == _steps
          ? 'Maximum loyalty level reached'
          : end == null
          ? 'Loyalty rewards are closed'
          : nextVisit == null
          ? 'No further eligible visits'
          : '${level == 0 ? '1 more visit to start' : '1 more visit to the next checkpoint'}$timeLeft',
      highlightNote: visitComplete,
      detail: visitComplete
          ? nextVisit == null
                ? 'No further eligible visits'
                : 'Next eligible visit · ${_localDateTime(context, nextVisit)}'
          : progress.willLoseLoyalty
          ? 'Miss this month and drop to level ${level - 1}.'
          : null,
    );
  }

  String _localDateTime(BuildContext context, DateTime date) {
    final local = date.toLocal();
    final time = MaterialLocalizations.of(context).formatTimeOfDay(
      TimeOfDay.fromDateTime(local),
      alwaysUse24HourFormat: MediaQuery.alwaysUse24HourFormatOf(context),
    );
    return '${dateLabel(context, local)} at $time';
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
          'Spend ${passportMoneyLabel(context, opportunity.spendPaise)} more',
        if (opportunity.visits > 0)
          '${opportunity.spendPaise > 0 ? 'complete' : 'Complete'} '
              '${opportunity.visits} eligible monthly ${opportunity.visits == 1 ? 'visit' : 'visits'}',
      ];
      detail =
          '${actions.join(' and ')} to unlock ${discountLabel(opportunity.discount)} off';
    }
    return _PassportCard(
      color: customerInk,
      tier: goalTier,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        spacing: 3,
        children: [
          Text(
            'NEXT GOAL',
            style: _label.copyWith(
              color: goalTier == null
                  ? customerAccent
                  : passportTierMetals[goalTier],
            ),
          ),
          Text(
            title,
            style: _headline.copyWith(
              color: goalTier == null ? Colors.white : customerInk,
              fontSize: 20,
            ),
          ),
          Text(
            detail,
            style: _caption.copyWith(
              color: goalTier == null ? Colors.white : customerInk,
            ),
          ),
        ],
      ),
    );
  }
}

class _PassportCard extends StatelessWidget {
  const _PassportCard({
    required this.child,
    this.color = Colors.white,
    this.tier,
  });

  final Widget child;
  final Color color;
  final int? tier;

  @override
  Widget build(BuildContext context) => DecoratedBox(
    decoration: BoxDecoration(
      color: color,
      borderRadius: BorderRadius.circular(customerRadius),
      gradient: tier == null
          ? null
          : LinearGradient(
              begin: const Alignment(-1, -.6),
              end: const Alignment(1, .6),
              stops: const [0, .51, 1],
              colors: passportTierFinishes[tier!],
            ),
    ),
    child: Padding(
      padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 14),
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
    this.detail,
    this.unavailable,
  });

  final String title;
  final String? trailing, headline, note, detail, unavailable;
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
                flex: 2,
                child: Text(
                  text,
                  textAlign: TextAlign.end,
                  style: highlightTrailing
                      ? _label.copyWith(color: customerSuccess, fontSize: 14)
                      : _label,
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
          const SizedBox(height: 12),
          progress,
        ],
        if (note case final text?) ...[
          const SizedBox(height: 6),
          DecoratedBox(
            decoration: BoxDecoration(
              color: customerTint,
              borderRadius: BorderRadius.circular(10),
            ),
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 7),
              child: Text(
                text,
                style: _label.copyWith(
                  color: highlightNote ? customerSuccess : customerInk,
                  fontSize: 13,
                ),
              ),
            ),
          ),
        ],
        if (detail case final text?) ...[
          const SizedBox(height: 5),
          Text(text, style: _caption),
        ],
      ],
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
  });

  final String label;
  final double position;
  final int completed, count;
  final bool hasUpcoming;
  final ValueChanged<int>? onCheckpoint;

  @override
  Widget build(BuildContext context) {
    const columns = 6;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        TweenAnimationBuilder<double>(
          duration: MediaQuery.disableAnimationsOf(context)
              ? Duration.zero
              : passportMotion,
          curve: Curves.easeOutCubic,
          tween: Tween(end: position.clamp(0.0, 1.0)),
          builder: (context, value, _) => LinearProgressIndicator(
            semanticsLabel: label,
            value: value,
            minHeight: 8,
            borderRadius: BorderRadius.circular(4),
            color: customerAccent,
            backgroundColor: customerLine,
          ),
        ),
        const SizedBox(height: 9),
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
          child: Padding(
            padding: const EdgeInsets.all(2),
            child: Center(
              child: SizedBox.square(
                dimension: 34,
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: done
                        ? customerInk
                        : upcoming
                        ? customerTint
                        : customerLine,
                    border: upcoming ? Border.all(color: customerAccent) : null,
                  ),
                  child: Center(
                    child: done
                        ? const Icon(
                            Icons.check_rounded,
                            color: Colors.white,
                            size: 20,
                          )
                        : Padding(
                            padding: const EdgeInsets.all(3),
                            child: FittedBox(
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '$index',
                                style: _label.copyWith(
                                  color: customerInk,
                                  fontSize: 13,
                                ),
                              ),
                            ),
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

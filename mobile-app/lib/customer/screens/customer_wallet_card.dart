import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../models/customer_membership.dart';
import '../models/customer_passport_progress.dart';
import 'customer_components.dart';

const customerBronzeCardColor = Color(0xFFEBD0B6);

const passportTierMetals = [
  Color(0xFF834521),
  Color(0xFF4D5D70),
  Color(0xFF78520F),
  Color(0xFF40515B),
];

const _metalFinishes = [
  [customerBronzeCardColor, Color(0xFFFFEFE4), Color(0xFFE4BD9F)],
  [Color(0xFFD7DFE8), Color(0xFFF6F8FA), Color(0xFFCAD4E1)],
  [Color(0xFFEBD397), Color(0xFFFFF4D5), Color(0xFFE5CA88)],
  [Color(0xFFD2DAE0), Color(0xFFF9FCFD), Color(0xFFC5D2D7)],
];

const passportTierFinishes = [
  [Color(0xFFF3DBC6), Color(0xFFF9F7F5), Color(0xFFDAB393)],
  [Color(0xFFDCE3ED), Color(0xFFF9F7F5), Color(0xFFBDC9D9)],
  [Color(0xFFF4E6BB), Color(0xFFF9F7F5), Color(0xFFDCC48B)],
  [Color(0xFFDFE3EC), Color(0xFFF9F7F5), Color(0xFFBABFD1)],
];

const passportTierSymbols = [
  Icons.military_tech_rounded,
  Icons.workspace_premium_rounded,
  Icons.emoji_events_rounded,
  Icons.diamond_rounded,
];

const passportMotion = Duration(milliseconds: 320);

String passportMoneyLabel(BuildContext context, int paise) {
  final whole = MaterialLocalizations.of(context).formatDecimal(paise ~/ 100);
  final cents = paise % 100;
  return cents == 0 ? '₹$whole' : '₹$whole.${cents.toString().padLeft(2, '0')}';
}

class CustomerWalletCard extends StatelessWidget {
  const CustomerWalletCard({
    super.key,
    required this.membership,
    required this.now,
    this.onTap,
    this.passport = false,
    this.favorite = false,
    this.onFavorite,
  });

  final CustomerMembership membership;
  final DateTime now;
  final VoidCallback? onTap, onFavorite;
  final bool passport, favorite;

  @override
  Widget build(BuildContext context) {
    final tier = passportTier(membership, now);
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : passportMotion;
    if (!passport) return _buildWallet(context, tier, motion);

    final metal = passportTierMetals[tier];
    final theme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(16);
    return AnimatedContainer(
      duration: motion,
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        borderRadius: radius,
        border: Border.all(color: passportTierFinishes[tier].last),
        gradient: LinearGradient(
          begin: const Alignment(-1, -.6),
          end: const Alignment(1, .6),
          stops: const [0, .51, 1],
          colors: passportTierFinishes[tier],
        ),
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    CustomerAvatar(url: membership.businessLogo, size: 36),
                    const SizedBox(width: 8),
                    Expanded(
                      flex: 3,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            membership.businessName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.titleMedium?.copyWith(
                              color: customerInk,
                              fontSize: 14,
                              fontWeight: FontWeight.w600,
                              height: 1.2,
                            ),
                          ),
                          if (membership.plan.name.isNotEmpty) ...[
                            const SizedBox(height: 2),
                            Text(
                              membership.plan.name,
                              maxLines: 1,
                              overflow: TextOverflow.ellipsis,
                              style: theme.bodySmall?.copyWith(
                                color: customerMuted,
                                fontSize: 11,
                                height: 1.2,
                              ),
                            ),
                          ],
                        ],
                      ),
                    ),
                    const SizedBox(width: 6),
                    Flexible(
                      child: _CardStatus(
                        text: membership.statusAt(now),
                        active: membership.isActiveAt(now),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 10),
                Row(
                  children: [
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              'UNLOCKED DISCOUNT',
                              style: theme.labelMedium?.copyWith(
                                color: customerMuted,
                                fontSize: 9,
                                height: 1.2,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          FittedBox(
                            fit: BoxFit.scaleDown,
                            child: Text(
                              discountLabel(membership.discountAt(now)),
                              style: theme.headlineMedium?.copyWith(
                                color: customerInk,
                                fontSize: 34,
                                fontWeight: FontWeight.w600,
                                height: 1.26,
                              ),
                            ),
                          ),
                          const SizedBox(height: 2),
                          AnimatedSwitcher(
                            duration: motion,
                            layoutBuilder: (current, previous) => Stack(
                              alignment: AlignmentDirectional.centerStart,
                              children: [...previous, ?current],
                            ),
                            child: FittedBox(
                              key: ValueKey(tier),
                              fit: BoxFit.scaleDown,
                              child: Text(
                                '${passportTierNames[tier].toUpperCase()} MEMBER',
                                semanticsLabel:
                                    '${passportTierNames[tier]} tier',
                                style: theme.labelLarge?.copyWith(
                                  color: metal,
                                  fontSize: 10,
                                  fontWeight: FontWeight.w600,
                                  height: 1.2,
                                ),
                              ),
                            ),
                          ),
                        ],
                      ),
                    ),
                    const SizedBox(width: 8),
                    PassportTierEmblem(tier: tier, size: 44, passport: true),
                  ],
                ),
                const SizedBox(height: 10),
                const Divider(height: 1, color: customerLine),
                const SizedBox(height: 10),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      child: _CardStat(
                        'Total saved',
                        passportMoneyLabel(context, membership.savingsPaise),
                      ),
                    ),
                    Expanded(
                      child: _CardStat(
                        'Total visits',
                        '${membership.completedVisits}',
                      ),
                    ),
                    Expanded(
                      child: _CardStat(
                        'Valid until',
                        dateLabel(context, membership.expiry),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }

  Widget _buildWallet(BuildContext context, int tier, Duration motion) {
    final theme = Theme.of(context).textTheme;
    final radius = BorderRadius.circular(22);
    final discount = discountLabel(membership.discountAt(now));
    return AnimatedContainer(
      duration: motion,
      curve: Curves.easeInOut,
      decoration: BoxDecoration(
        color: _metalFinishes[tier].first,
        borderRadius: radius,
      ),
      child: Material(
        type: MaterialType.transparency,
        borderRadius: radius,
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          excludeFromSemantics: true,
          canRequestFocus: false,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 12),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Row(
                  children: [
                    Expanded(
                      flex: 2,
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            membership.businessName,
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: theme.titleLarge?.copyWith(
                              color: customerInk,
                              fontSize: 20,
                              fontWeight: FontWeight.w800,
                              height: 1.15,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            '${passportTierNames[tier]} level',
                            style: theme.bodyMedium?.copyWith(
                              color: passportTierMetals[tier],
                              fontSize: 13,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                    if (onFavorite != null)
                      IconButton(
                        tooltip: favorite ? 'Remove favorite' : 'Add favorite',
                        onPressed: onFavorite,
                        icon: Icon(
                          favorite ? Icons.favorite : Icons.favorite_border,
                          size: 18,
                          color: customerInk,
                        ),
                      ),
                    const SizedBox(width: 6),
                    Expanded(
                      child: Align(
                        alignment: AlignmentDirectional.centerEnd,
                        child: Container(
                          constraints: const BoxConstraints(minWidth: 94),
                          padding: const EdgeInsets.symmetric(
                            horizontal: 8,
                            vertical: 6,
                          ),
                          decoration: const ShapeDecoration(
                            color: Colors.white,
                            shape: StadiumBorder(),
                          ),
                          child: Text(
                            membership.statusAt(now),
                            textAlign: TextAlign.center,
                            style: theme.labelMedium?.copyWith(
                              color: customerInk,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 6),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.end,
                  children: [
                    Expanded(
                      child: FittedBox(
                        fit: BoxFit.scaleDown,
                        alignment: AlignmentDirectional.centerStart,
                        child: Text(
                          discount,
                          semanticsLabel: '$discount unlocked discount',
                          style: theme.headlineMedium?.copyWith(
                            color: customerInk,
                            fontSize: 32,
                            fontWeight: FontWeight.w800,
                            height: 1.1,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 12),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.end,
                        children: [
                          Text(
                            'Valid until',
                            textAlign: TextAlign.end,
                            style: theme.bodySmall?.copyWith(
                              color: passportTierMetals[tier],
                              height: 1.2,
                            ),
                          ),
                          const SizedBox(height: 2),
                          Text(
                            dateLabel(context, membership.expiry),
                            textAlign: TextAlign.end,
                            style: theme.titleSmall?.copyWith(
                              color: customerInk,
                              fontWeight: FontWeight.w700,
                              height: 1.2,
                            ),
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
                if (onTap != null) ...[
                  const SizedBox(height: 8),
                  FilledButton(
                    onPressed: onTap,
                    style: FilledButton.styleFrom(
                      backgroundColor: customerInk,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(32),
                      padding: const EdgeInsets.symmetric(vertical: 6),
                      visualDensity: VisualDensity.standard,
                      tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                      shape: const StadiumBorder(),
                    ),
                    child: const Text('View passport'),
                  ),
                ],
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class PassportTierEmblem extends StatelessWidget {
  const PassportTierEmblem({
    super.key,
    required this.tier,
    required this.size,
    this.passport = false,
  });
  final int tier;
  final double size;
  final bool passport;

  @override
  Widget build(BuildContext context) {
    final metal = passportTierMetals[tier];
    final motion = MediaQuery.disableAnimationsOf(context)
        ? Duration.zero
        : passportMotion;
    return AnimatedContainer(
      duration: motion,
      width: size,
      height: size,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        border: Border.all(
          color: passport
              ? passportTierFinishes[tier].last
              : metal.withValues(alpha: .28),
        ),
        color: passport ? passportTierFinishes[tier].first : null,
        gradient: passport
            ? null
            : LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [_metalFinishes[tier][1], _metalFinishes[tier].last],
              ),
      ),
      child: AnimatedSwitcher(
        duration: motion,
        child: passport
            ? CustomPaint(
                key: ValueKey(tier),
                size: Size.square(size > 30 ? 13 : 10),
                painter: _PassportTierMark(tier, metal),
              )
            : Icon(
                passportTierSymbols[tier],
                key: ValueKey(tier),
                size: size * .52,
                color: metal,
              ),
      ),
    );
  }
}

class _PassportTierMark extends CustomPainter {
  const _PassportTierMark(this.tier, this.color);

  final int tier;
  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final points = tier == 1 ? 12 : 4;
    final path = Path();
    final center = size.center(Offset.zero);
    for (var index = 0; index < points * 2; index++) {
      final angle = math.pi * (index / points - .5);
      final inner = tier == 3
          ? .707
          : tier == 1
          ? .7
          : .44;
      final radius = size.width / 2 * (index.isEven ? 1 : inner);
      final point = center + Offset(math.cos(angle), math.sin(angle)) * radius;
      if (index == 0) {
        path.moveTo(point.dx, point.dy);
      } else {
        path.lineTo(point.dx, point.dy);
      }
    }
    canvas.drawPath(path..close(), Paint()..color = color);
  }

  @override
  bool shouldRepaint(_PassportTierMark oldDelegate) =>
      oldDelegate.tier != tier || oldDelegate.color != color;
}

class _CardStatus extends StatelessWidget {
  const _CardStatus({required this.text, required this.active});
  final String text;
  final bool active;

  @override
  Widget build(BuildContext context) {
    final color = active ? customerSuccess : customerInk;
    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Icon(Icons.circle, size: 5, color: color),
        const SizedBox(width: 5),
        Flexible(
          child: Text(
            text,
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: Theme.of(context).textTheme.labelMedium?.copyWith(
              color: color,
              fontSize: 10,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ),
      ],
    );
  }
}

class _CardStat extends StatelessWidget {
  const _CardStat(this.label, this.value);
  final String label, value;

  @override
  Widget build(BuildContext context) => Padding(
    padding: const EdgeInsetsDirectional.only(end: 5),
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          label,
          maxLines: 2,
          overflow: TextOverflow.ellipsis,
          style: Theme.of(context).textTheme.bodySmall
              ?.copyWith(color: customerMuted, fontSize: 10, height: 1.2),
        ),
        const SizedBox(height: 2),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: AlignmentDirectional.centerStart,
          child: Text(
            value,
            style: Theme.of(context).textTheme.labelLarge?.copyWith(
              color: customerInk,
              fontSize: 13,
              fontWeight: FontWeight.w600,
              height: 1.2,
            ),
          ),
        ),
      ],
    ),
  );
}

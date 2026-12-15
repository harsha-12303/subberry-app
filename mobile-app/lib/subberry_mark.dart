import 'package:flutter/material.dart';

import 'portal_theme.dart';

class SubberryMark extends StatelessWidget {
  const SubberryMark({
    super.key,
    this.lightColor = portalGreen,
    this.darkColor = portalGreenDark,
  });

  final Color lightColor;
  final Color darkColor;

  @override
  Widget build(BuildContext context) => SizedBox(
    width: 47,
    height: 47,
    child: Stack(
      children: [
        Positioned(
          left: 17,
          top: 0,
          child: Transform.rotate(
            angle: -.52,
            child: SizedBox(
              width: 15,
              height: 8,
              child: DecoratedBox(
                decoration: BoxDecoration(
                  color: darkColor,
                  borderRadius: const BorderRadius.only(
                    topLeft: Radius.circular(9),
                    bottomRight: Radius.circular(9),
                  ),
                ),
              ),
            ),
          ),
        ),
        Positioned(left: 4, top: 13, child: _BerryDot(lightColor)),
        Positioned(left: 22, top: 12, child: _BerryDot(darkColor)),
        Positioned(left: 13, top: 24, child: _BerryDot(lightColor)),
      ],
    ),
  );
}

class _BerryDot extends StatelessWidget {
  const _BerryDot(this.color);

  final Color color;

  @override
  Widget build(BuildContext context) => SizedBox.square(
    dimension: 21,
    child: DecoratedBox(
      decoration: BoxDecoration(color: color, shape: BoxShape.circle),
    ),
  );
}

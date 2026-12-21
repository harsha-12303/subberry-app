import 'package:flutter/material.dart';

const customerTierStyles = [
  CustomerTierStyle([Color(0xFFF5E5D5), Color(0xFFE9C5A5), Color(0xFFD9AA82)]),
  CustomerTierStyle([Color(0xFFF4F6F8), Color(0xFFE1E6EC), Color(0xFFC5CED8)]),
  CustomerTierStyle([Color(0xFFFFF6DA), Color(0xFFF5E4AC), Color(0xFFE6CB7C)]),
  CustomerTierStyle([Color(0xFFF0F1FA), Color(0xFFDDE2F0), Color(0xFFC1CBE0)]),
];

class CustomerTierStyle {
  const CustomerTierStyle(this._colors);

  final List<Color> _colors;

  Color get edge => _colors.last;

  LinearGradient get gradient => LinearGradient(
    begin: Alignment.topLeft,
    end: Alignment.bottomRight,
    stops: const [0, .51, 1],
    colors: _colors,
  );
}

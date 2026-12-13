import 'package:flutter/material.dart';

import '../design/subberry_theme.dart';

class BusinessCategory {
  const BusinessCategory(this.name, this.icon, this.tint);

  final String name;
  final IconData icon;
  final Color tint;
}

const businessCategories = <BusinessCategory>[
  BusinessCategory(
    'Food & Dining',
    Icons.restaurant_rounded,
    SubberryColors.surface,
  ),
  BusinessCategory(
    'Fitness',
    Icons.fitness_center_rounded,
    SubberryColors.surface,
  ),
  BusinessCategory('Pet Care', Icons.pets_rounded, SubberryColors.surface),
  BusinessCategory(
    'Salon & Grooming',
    Icons.content_cut_rounded,
    SubberryColors.surface,
  ),
  BusinessCategory(
    'Retail and Shopping',
    Icons.shopping_bag_rounded,
    SubberryColors.surface,
  ),
  BusinessCategory(
    'Health & Wellness',
    Icons.spa_rounded,
    SubberryColors.surface,
  ),
  BusinessCategory('Cafés', Icons.coffee_rounded, SubberryColors.surface),
  BusinessCategory('Dining', Icons.restaurant_rounded, SubberryColors.surface),
  BusinessCategory('Wellness', Icons.spa_rounded, SubberryColors.surface),
  BusinessCategory(
    'Shopping',
    Icons.shopping_bag_rounded,
    SubberryColors.surface,
  ),
  BusinessCategory('More', Icons.more_horiz_rounded, SubberryColors.surface),
];

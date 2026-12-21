import 'package:flutter/material.dart';

import '../design/subberry_theme.dart';

class BusinessCategory {
  const BusinessCategory(this.name, this.icon, this.tint, this.photo);

  final String name;
  final IconData icon;
  final Color tint;
  final String photo;
}

const businessCategories = <BusinessCategory>[
  BusinessCategory(
    'Food & Dining',
    Icons.restaurant_rounded,
    SubberryColors.surface,
    'food-dining',
  ),
  BusinessCategory(
    'Fitness',
    Icons.fitness_center_rounded,
    SubberryColors.surface,
    'fitness',
  ),
  BusinessCategory(
    'Pet Care',
    Icons.pets_rounded,
    SubberryColors.surface,
    'pet-care',
  ),
  BusinessCategory(
    'Salon & Grooming',
    Icons.content_cut_rounded,
    SubberryColors.surface,
    'salon-grooming',
  ),
  BusinessCategory(
    'Retail & Shopping',
    Icons.shopping_bag_rounded,
    SubberryColors.surface,
    'retail-shopping',
  ),
  BusinessCategory(
    'Health & Wellness',
    Icons.spa_rounded,
    SubberryColors.surface,
    'health-and-wellness',
  ),
  BusinessCategory(
    'Movies & Entertainment',
    Icons.movie_rounded,
    SubberryColors.surface,
    'movies-entertainment',
  ),
  BusinessCategory(
    'More',
    Icons.more_horiz_rounded,
    SubberryColors.surface,
    'more',
  ),
];

String? canonicalBusinessCategoryName(String category) {
  final key = switch (category.trim().toLowerCase()) {
    'cafés' || 'cafes' || 'dining' => 'food & dining',
    'retail and shopping' || 'shopping' => 'retail & shopping',
    'wellness' => 'health & wellness',
    final key => key,
  };
  return businessCategories
      .where((item) => item.name.toLowerCase() == key)
      .firstOrNull
      ?.name;
}

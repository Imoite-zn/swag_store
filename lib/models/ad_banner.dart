import 'package:flutter/material.dart';
import 'package:shoe_app/models/product.dart';

/// Where on the home page an ad can run.
enum AdPlacement { hero, side, inline }

/// A paid banner. Tapping it opens [vendorId]'s shop, or [category] if no shop
/// is set.
class AdBanner {
  const AdBanner({
    required this.id,
    required this.placement,
    required this.advertiser,
    required this.headline,
    required this.body,
    required this.cta,
    required this.background,
    required this.art,
    this.vendorId,
    this.category,
    this.startsAt,
    this.endsAt,
  }) : assert(vendorId != null || category != null);

  final String id;
  final AdPlacement placement;
  final String advertiser;
  final String headline;
  final String body;
  final String cta;
  final Color background;
  final List<(ProductArt, Color)> art;
  final String? vendorId;
  final Category? category;
  final DateTime? startsAt;
  final DateTime? endsAt;

  bool isRunning(DateTime now) =>
      (startsAt == null || !now.isBefore(startsAt!)) &&
      (endsAt == null || now.isBefore(endsAt!));
}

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

  factory AdBanner.fromJson(Map<String, dynamic> json) => AdBanner(
        id: json['id'] as String,
        placement: AdPlacement.values.byName(json['placement'] as String),
        advertiser: json['advertiser'] as String,
        headline: json['headline'] as String,
        body: json['body'] as String,
        cta: json['cta'] as String,
        background: colorFromHex(json['background'] as String),
        art: [
          for (final a in (json['art'] as List).cast<Map<String, dynamic>>())
            (
              ProductArt.values.byName(a['kind'] as String),
              colorFromHex(a['color'] as String)
            ),
        ],
        vendorId: json['shopId'] as String?,
        category: switch (json['category']) {
          final String name => Category.values.byName(name),
          _ => null,
        },
      );
}

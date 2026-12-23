import 'package:flutter/material.dart';
import 'package:shoe_app/models/business.dart';
import 'package:shoe_app/models/product.dart';

/// Where on the home page an ad can run.
enum AdPlacement {
  hero('Main banner', 'The big rotating banner at the top'),
  side('Side banner', 'Beside the main banner'),
  inline('Wide banner', 'Across the page, between products');

  const AdPlacement(this.label, this.details);
  final String label;
  final String details;
}

/// A paid banner. Tapping it opens [vendorId]'s shop, a [category] or, for an
/// outside business, its [website].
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
    this.website,
    this.status = ReviewStatus.approved,
    this.weeks,
    this.price = 0,
    this.paid = true,
    this.startsAt,
    this.endsAt,
  }) : assert(vendorId != null || category != null || website != null);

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
  final Uri? website;

  // The rest only matters to whoever booked the ad, and to staff.
  final ReviewStatus status;
  final int? weeks;

  /// In KES cents. Zero when a stall plan includes it.
  final int price;
  final bool paid;
  final DateTime? startsAt;
  final DateTime? endsAt;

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
        website: switch (json['url']) {
          final String url => Uri.parse(url),
          _ => null,
        },
        status: ReviewStatus.values.byName(json['status'] as String),
        weeks: json['weeks'] as int?,
        price: json['priceMinor'] as int,
        paid: json['paid'] as bool,
        startsAt: dateFrom(json['startsAt']),
        endsAt: dateFrom(json['endsAt']),
      );
}

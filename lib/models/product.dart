import 'package:flutter/material.dart';
import 'package:shoe_app/models/money.dart';

/// Every category the marketplace accepts. There is deliberately no "other":
/// a product that fits none of these does not belong on an organic store.
enum Category {
  freshProduce('Fruit & veg', Icons.eco_outlined, Color(0xFFDDF0C8)),
  pantry('Pantry', Icons.rice_bowl_outlined, Color(0xFFFCE6C2)),
  dairyEggs('Dairy & eggs', Icons.egg_outlined, Color(0xFFFFF1B8)),
  drinks('Tea & juice', Icons.emoji_food_beverage_outlined, Color(0xFFFFD9C7)),
  wellness('Herbs & wellness', Icons.spa_outlined, Color(0xFFD3EFE4)),
  bodyCare('Body care', Icons.soap_outlined, Color(0xFFE4E3F8)),
  baby('Baby', Icons.child_care_outlined, Color(0xFFD5EAF7));

  const Category(this.label, this.icon, this.tint);
  final String label;
  final IconData icon;
  final Color tint;
}

enum Diet {
  vegan('Vegan'),
  glutenFree('Gluten free'),
  dairyFree('Dairy free'),
  noAddedSugar('No added sugar'),
  raw('Raw');

  const Diet(this.label);
  final String label;
}

/// Built-in illustrations. Drawn in code, so listings look consistent and need
/// no image hosting.
enum ProductArt {
  apple('Round fruit'),
  avocado('Avocado'),
  greens('Leafy greens'),
  carrot('Root vegetable'),
  berries('Berries'),
  bottle('Bottle'),
  jar('Jar'),
  pouch('Pouch'),
  carton('Carton'),
  eggs('Eggs'),
  tube('Tube');

  const ProductArt(this.label);
  final String label;
}

enum ReviewStatus {
  pending('In review'),
  approved('Approved'),
  rejected('Not approved');

  const ReviewStatus(this.label);
  final String label;
}

class Product {
  const Product({
    required this.id,
    required this.vendorId,
    required this.vendorName,
    required this.name,
    required this.description,
    required this.ingredients,
    required this.category,
    required this.price,
    required this.currency,
    required this.unit,
    required this.art,
    required this.color,
    this.oldPrice,
    this.diets = const {},
    this.sponsored = false,
    this.status = ReviewStatus.pending,
  });

  final String id;
  final String vendorId;
  final String vendorName;
  final String name;
  final String description;
  final String ingredients;
  final Category category;

  /// In the smallest unit of [currency], such as cents.
  final int price;
  final Currency currency;

  /// Price before a deal. Null when the product is not on offer.
  final int? oldPrice;
  final String unit;
  final ProductArt art;
  final Color color;
  final Set<Diet> diets;

  /// Paid placement. Must always be labelled where it is shown.
  final bool sponsored;
  final ReviewStatus status;

  bool get onDeal => oldPrice != null && oldPrice! > price;
  int get discountPercent =>
      onDeal ? ((1 - price / oldPrice!) * 100).round() : 0;

  factory Product.fromJson(Map<String, dynamic> json) => Product(
        id: json['id'] as String,
        vendorId: json['shopId'] as String,
        vendorName: json['shopName'] as String,
        name: json['name'] as String,
        description: json['description'] as String,
        ingredients: json['ingredients'] as String,
        category: Category.values.byName(json['category'] as String),
        price: json['priceMinor'] as int,
        oldPrice: json['oldPriceMinor'] as int?,
        currency: Currency.fromCode(json['currency'] as String),
        unit: json['unit'] as String,
        art: ProductArt.values.byName(json['art'] as String),
        color: colorFromHex(json['color'] as String),
        diets: {
          for (final d in json['diets'] as List)
            Diet.values.byName(d as String),
        },
        sponsored: json['sponsored'] as bool,
        status: ReviewStatus.values.byName(json['status'] as String),
      );
}

Color colorFromHex(String hex) =>
    Color(0xFF000000 | int.parse(hex.substring(1), radix: 16));

String colorToHex(Color color) => '#${[
      color.r,
      color.g,
      color.b
    ].map((c) => (c * 255).round().toRadixString(16).padLeft(2, '0')).join()}';

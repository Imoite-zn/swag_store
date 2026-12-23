import 'package:shoe_app/models/product.dart';
import 'package:shoe_app/models/vendor.dart';

/// The rules that keep the marketplace organic. This is an automatic first
/// screen; a person still has to approve every shop and every product.
class OrganicPolicy {
  static const certifyingBodies = [
    'USDA Organic',
    'EU Organic',
    'Soil Association',
    'Ecocert',
    'COSMOS Organic',
    'Kilimohai',
    'Other accredited body',
  ];

  /// Terms that cannot appear in a certified-organic ingredient list.
  static const prohibitedTerms = [
    'acesulfame',
    'artificial',
    'aspartame',
    'bha',
    'bht',
    'formaldehyde',
    'genetically modified',
    'glyphosate',
    'high fructose corn syrup',
    'monosodium glutamate',
    'msg',
    'paraben',
    'parabens',
    'methylparaben',
    'propylparaben',
    'phthalate',
    'phthalates',
    'potassium sorbate',
    'sodium benzoate',
    'sodium laureth sulfate',
    'sodium lauryl sulfate',
    'sucralose',
    'synthetic',
    'tartrazine',
  ];

  static List<String> prohibitedIn(String text) {
    final lower = text.toLowerCase();
    return [
      for (final term in prohibitedTerms)
        if (RegExp('\\b${RegExp.escape(term)}\\b').hasMatch(lower)) term,
    ];
  }

  /// Returns the problem with a certificate, or null if it can be reviewed.
  static String? certificateProblem(OrganicCertificate c, DateTime now) {
    if (c.number.trim().length < 5) {
      return 'Enter the full certificate number.';
    }
    if (!c.isValidOn(now)) {
      return 'This certificate has expired. Renew it before opening a shop.';
    }
    return null;
  }

  static String? ingredientsProblem(String ingredients) {
    if (ingredients.trim().isEmpty) return 'List every ingredient.';
    final found = prohibitedIn(ingredients);
    if (found.isEmpty) return null;
    return 'Not allowed in organic products: ${found.join(', ')}.';
  }

  static String? productProblem(Product p) {
    if (p.name.trim().isEmpty) return 'Enter a product name.';
    if (!p.price.isFinite || p.price <= 0) {
      return 'Enter a price above zero.';
    }
    return ingredientsProblem(p.ingredients);
  }
}

import 'package:flutter/material.dart';
import 'package:shoe_app/models/money.dart';
import 'package:shoe_app/models/product.dart';

class OrganicCertificate {
  const OrganicCertificate({
    required this.body,
    required this.number,
    required this.expires,
  });

  /// Bodies a vendor can choose from. The backend holds the same list.
  static const bodies = [
    'USDA Organic',
    'EU Organic',
    'Soil Association',
    'Ecocert',
    'COSMOS Organic',
    'Kilimohai',
    'Other accredited body',
  ];

  final String body;
  final String number;

  /// The last day it is valid.
  final DateTime expires;

  factory OrganicCertificate.fromJson(Map<String, dynamic> json) =>
      OrganicCertificate(
        body: json['body'] as String,
        number: json['number'] as String,
        expires: DateTime.parse(json['expires'] as String),
      );

  Map<String, dynamic> toJson() => {
        'body': body,
        'number': number,
        'expires': '${expires.year.toString().padLeft(4, '0')}-'
            '${expires.month.toString().padLeft(2, '0')}-'
            '${expires.day.toString().padLeft(2, '0')}',
      };
}

class Vendor {
  const Vendor({
    required this.id,
    required this.name,
    required this.tagline,
    required this.location,
    required this.email,
    required this.certificate,
    required this.color,
    required this.currency,
    required this.status,
    required this.isOpen,
  });

  final String id;
  final String name;
  final String tagline;
  final String location;

  /// Known only to the shop's owner and staff. Empty for everyone else.
  final String email;
  final OrganicCertificate certificate;
  final Color color;

  /// What new products are priced in unless the vendor chooses otherwise.
  final Currency currency;
  final ReviewStatus status;

  /// Approved, with a current certificate.
  final bool isOpen;

  /// Turned down, or approved with a certificate that has since expired.
  bool get canApplyAgain =>
      status == ReviewStatus.rejected ||
      (status == ReviewStatus.approved && !isOpen);

  factory Vendor.fromJson(Map<String, dynamic> json) => Vendor(
        id: json['id'] as String,
        name: json['name'] as String,
        tagline: json['tagline'] as String,
        location: json['location'] as String,
        email: json['email'] as String? ?? '',
        certificate: OrganicCertificate.fromJson(
            json['certificate'] as Map<String, dynamic>),
        color: colorFromHex(json['color'] as String),
        currency: Currency.fromCode(json['currency'] as String),
        status: ReviewStatus.values.byName(json['status'] as String),
        isOpen: json['open'] as bool,
      );
}

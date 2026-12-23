import 'package:flutter/material.dart';
import 'package:shoe_app/models/product.dart';

class OrganicCertificate {
  const OrganicCertificate({
    required this.body,
    required this.number,
    required this.expires,
  });

  final String body;
  final String number;
  final DateTime expires;

  /// Valid through the end of the expiry date.
  bool isValidOn(DateTime now) =>
      now.isBefore(DateTime(expires.year, expires.month, expires.day + 1));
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
    this.status = ReviewStatus.pending,
  });

  final String id;
  final String name;
  final String tagline;
  final String location;
  final String email;
  final OrganicCertificate certificate;
  final Color color;
  final ReviewStatus status;

  /// A shop may trade only while it is approved and its certificate is current.
  bool canTradeOn(DateTime now) =>
      status == ReviewStatus.approved && certificate.isValidOn(now);

  Vendor withStatus(ReviewStatus status) => Vendor(
        id: id,
        name: name,
        tagline: tagline,
        location: location,
        email: email,
        certificate: certificate,
        color: color,
        status: status,
      );
}

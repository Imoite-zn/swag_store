import 'package:flutter/material.dart';
import 'package:shoe_app/models/business.dart';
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
        'expires': dayToJson(expires),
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
    required this.delivery,
    required this.payments,
    this.planId,
    this.planUntil,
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

  /// Approved, with a current certificate and stall plan.
  final bool isOpen;

  final List<DeliveryOption> delivery;

  /// The ways to pay that the vendor has switched on.
  final List<PaymentMethod> payments;

  /// The stall plan last paid for, and the last day it covers. Known only to
  /// the shop's owner and staff.
  final String? planId;
  final DateTime? planUntil;

  /// Turned down, or approved with a certificate that has since expired.
  bool get canApplyAgain =>
      status == ReviewStatus.rejected ||
      (status == ReviewStatus.approved &&
          !isOpen &&
          certificate.expires.isBefore(DateUtils.dateOnly(DateTime.now())));

  List<DeliveryOption> deliveryFor(Currency currency) =>
      delivery.where((d) => d.currency == currency).toList();

  List<PaymentMethod> paymentsFor(Currency currency) =>
      payments.where((m) => m.takes(currency)).toList();

  /// Whether shoppers can check out with prices in [currency].
  bool takesOrders(Currency currency) =>
      deliveryFor(currency).isNotEmpty && paymentsFor(currency).isNotEmpty;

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
        delivery: [
          for (final d in json['delivery'] as List)
            DeliveryOption.fromJson(d as Map<String, dynamic>),
        ],
        payments: PaymentMethod.listFrom(json['payments']),
        planId: json['plan'] as String?,
        planUntil: dateFrom(json['planUntil']),
      );
}

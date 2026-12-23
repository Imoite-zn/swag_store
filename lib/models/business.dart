import 'package:flutter/material.dart';
import 'package:shoe_app/models/money.dart';

/// A stall plan, paid for a year at a time in KES.
class Plan {
  const Plan({
    required this.id,
    required this.name,
    required this.price,
    required this.maxProducts,
    required this.maxDelivery,
    required this.maxPromoted,
    required this.bannerWeeks,
  });

  final String id;
  final String name;
  final int price;

  /// Null when there is no limit.
  final int? maxProducts;
  final int maxDelivery;
  final int maxPromoted;

  /// Weeks of home page banners included each year.
  final int bannerWeeks;

  List<String> get features => [
        maxProducts == null
            ? 'Unlimited products'
            : 'Up to $maxProducts products',
        'M-Pesa and Pesapal checkout',
        'Up to $maxDelivery delivery options',
        if (maxPromoted > 0) '$maxPromoted products promoted in listings',
        if (bannerWeeks > 0) '$bannerWeeks weeks of home page banner ads',
      ];

  factory Plan.fromJson(Map<String, dynamic> json) => Plan(
        id: json['id'] as String,
        name: json['name'] as String,
        price: json['priceMinor'] as int,
        maxProducts: json['maxProducts'] as int?,
        maxDelivery: json['maxDelivery'] as int,
        maxPromoted: json['maxPromoted'] as int,
        bannerWeeks: json['bannerWeeks'] as int,
      );
}

enum DeliveryKind {
  pickup('Collect in person', Icons.storefront_outlined),
  rider('Local rider', Icons.two_wheeler_outlined),
  courier('Courier or parcel service', Icons.local_shipping_outlined);

  const DeliveryKind(this.label, this.icon);
  final String label;
  final IconData icon;
}

/// One way a shop gets orders to people.
class DeliveryOption {
  const DeliveryOption({
    required this.id,
    required this.kind,
    required this.name,
    required this.details,
    required this.fee,
    required this.freeOver,
    required this.currency,
  });

  /// Empty until the backend has saved it.
  final String id;
  final DeliveryKind kind;
  final String name;

  /// Where it covers and how long it takes.
  final String details;
  final int fee;

  /// Free when the goods come to at least this. Null if it never is.
  final int? freeOver;
  final Currency currency;

  int feeFor(int subtotal) =>
      freeOver != null && subtotal >= freeOver! ? 0 : fee;

  factory DeliveryOption.fromJson(Map<String, dynamic> json) => DeliveryOption(
        id: json['id'] as String,
        kind: DeliveryKind.values.byName(json['kind'] as String),
        name: json['name'] as String,
        details: json['details'] as String,
        fee: json['feeMinor'] as int,
        freeOver: json['freeOver'] as int?,
        currency: Currency.fromCode(json['currency'] as String),
      );

  Map<String, dynamic> toJson() => {
        'kind': kind.name,
        'name': name,
        'details': details,
        'feeMinor': fee,
        'freeOver': freeOver,
      };
}

enum PaymentMethod {
  mpesa('M-Pesa', 'We send a request to your phone. Enter your PIN to pay.'),
  pesapal('Pesapal', 'Pay by card or mobile money on Pesapal’s secure page.');

  const PaymentMethod(this.label, this.hint);
  final String label;
  final String hint;

  /// M-Pesa only moves Kenyan shillings.
  bool takes(Currency currency) => this != mpesa || currency == Currency.kes;

  static List<PaymentMethod> listFrom(Object? json) =>
      [for (final m in json as List) values.byName(m as String)];
}

/// A shop's saved way to get paid. The keys stay on the backend.
class PaymentAccount {
  const PaymentAccount(
      {required this.method, required this.label, required this.enabled});

  final PaymentMethod method;
  final String label;
  final bool enabled;

  factory PaymentAccount.fromJson(Map<String, dynamic> json) => PaymentAccount(
        method: PaymentMethod.values.byName(json['method'] as String),
        label: json['label'] as String,
        enabled: json['enabled'] as bool,
      );
}

enum PaymentStatus { pending, paid, failed }

/// One attempt to pay.
class Payment {
  const Payment({
    required this.id,
    required this.subject,
    required this.method,
    required this.amount,
    required this.currency,
    required this.status,
    required this.message,
    required this.receipt,
    required this.redirect,
    required this.paidAt,
  });

  final String id;
  final String subject;

  /// Null when staff recorded it.
  final PaymentMethod? method;
  final int amount;
  final Currency currency;
  final PaymentStatus status;

  /// Why it failed.
  final String message;
  final String receipt;

  /// Where the customer goes to pay, if they must leave the app.
  final Uri? redirect;
  final DateTime? paidAt;

  factory Payment.fromJson(Map<String, dynamic> json) => Payment(
        id: json['id'] as String,
        subject: json['subject'] as String,
        method: PaymentMethod.values
            .where((m) => m.name == json['method'])
            .firstOrNull,
        amount: json['amountMinor'] as int,
        currency: Currency.fromCode(json['currency'] as String),
        status: PaymentStatus.values.byName(json['status'] as String),
        message: json['message'] as String,
        receipt: json['receipt'] as String,
        redirect: switch (json['redirectUrl']) {
          final String url => Uri.parse(url),
          _ => null,
        },
        paidAt: dateFrom(json['paidAt']),
      );
}

enum OrderStatus {
  unpaid('Not paid', Color(0xFFFFE9A8)),
  paid('Paid', Color(0xFFDDF0C8)),
  sent('On its way', Color(0xFFD5EAF7)),
  done('Finished', Color(0xFFE6EBE7)),
  cancelled('Cancelled', Color(0xFFFFD6CC));

  const OrderStatus(this.label, this.color);
  final String label;
  final Color color;
}

class Order {
  const Order({
    required this.id,
    required this.number,
    required this.shopId,
    required this.shopName,
    required this.items,
    required this.name,
    required this.phone,
    required this.email,
    required this.address,
    required this.note,
    required this.deliveryKind,
    required this.deliveryName,
    required this.currency,
    required this.subtotal,
    required this.delivery,
    required this.total,
    required this.status,
    required this.createdAt,
    required this.payments,
  });

  final String id;
  final int number;
  final String shopId;
  final String shopName;
  final List<({String name, String unit, int price, int quantity})> items;
  final String name;
  final String phone;
  final String email;
  final String address;
  final String note;
  final DeliveryKind deliveryKind;
  final String deliveryName;
  final Currency currency;
  final int subtotal;
  final int delivery;
  final int total;
  final OrderStatus status;
  final DateTime createdAt;

  /// Payments that arrived.
  final List<({String method, String receipt, int amount})> payments;

  factory Order.fromJson(Map<String, dynamic> json) => Order(
        id: json['id'] as String,
        number: json['number'] as int,
        shopId: json['shopId'] as String,
        shopName: json['shopName'] as String,
        items: [
          for (final i in (json['items'] as List).cast<Map<String, dynamic>>())
            (
              name: i['name'] as String,
              unit: i['unit'] as String,
              price: i['priceMinor'] as int,
              quantity: i['quantity'] as int
            ),
        ],
        name: json['name'] as String,
        phone: json['phone'] as String,
        email: json['email'] as String,
        address: json['address'] as String,
        note: json['note'] as String,
        deliveryKind:
            DeliveryKind.values.byName(json['deliveryKind'] as String),
        deliveryName: json['deliveryName'] as String,
        currency: Currency.fromCode(json['currency'] as String),
        subtotal: json['subtotalMinor'] as int,
        delivery: json['deliveryMinor'] as int,
        total: json['totalMinor'] as int,
        status: OrderStatus.values.byName(json['status'] as String),
        createdAt: dateFrom(json['createdAt'])!,
        payments: [
          for (final p
              in (json['payments'] as List).cast<Map<String, dynamic>>())
            (
              method: p['method'] as String,
              receipt: p['receipt'] as String,
              amount: p['amountMinor'] as int
            ),
        ],
      );
}

/// What Mezens has earned, for staff.
class Income {
  const Income(
      {required this.stalls, required this.ads, required this.payments});

  /// In KES cents, over the last year.
  final int stalls;
  final int ads;
  final List<Payment> payments;

  factory Income.fromJson(Map<String, dynamic> json) => Income(
        stalls: json['stallMinor'] as int,
        ads: json['adsMinor'] as int,
        payments: [
          for (final p in json['payments'] as List)
            Payment.fromJson(p as Map<String, dynamic>),
        ],
      );
}

DateTime? dateFrom(Object? json) =>
    json == null ? null : DateTime.parse(json as String).toLocal();

/// A calendar day as the backend writes it, such as 2027-01-31.
String dayToJson(DateTime day) => '${day.year.toString().padLeft(4, '0')}-'
    '${day.month.toString().padLeft(2, '0')}-'
    '${day.day.toString().padLeft(2, '0')}';

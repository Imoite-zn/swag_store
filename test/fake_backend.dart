import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shoe_app/models/marketplace.dart';
import 'package:shoe_app/services/market_api.dart';

/// Stands in for the Go backend, serving its demo data. It keeps just enough
/// state for the screens; the real rules are tested in backend/.
class FakeBackend {
  FakeBackend() {
    final demo =
        jsonDecode(File('backend/internal/store/demo.json').readAsStringSync())
            as Map<String, dynamic>;
    shops = (demo['shops'] as List).cast();
    products = (demo['products'] as List).cast();
    ads = (demo['ads'] as List).cast();
    for (final s in shops) {
      (s['certificate'] as Map)['expires'] = '2099-01-01';
      s.addAll({
        'status': 'approved',
        'open': true,
        'payments': ['mpesa', 'pesapal'],
      });
      for (final (i, d) in (s['delivery'] as List).indexed) {
        (d as Map<String, dynamic>)
            .addAll({'id': 'd$i', 'currency': s['currency']});
      }
    }
    for (final p in products) {
      p['status'] = 'approved';
    }
    for (final ad in ads) {
      ad.addAll({'status': 'approved', 'priceMinor': 0, 'paid': true});
    }
  }

  late final List<Map<String, dynamic>> shops, products, ads;
  bool offline = false;
  bool staff = true;
  bool sessionValid = true;
  bool mustConfirmEmail = false;
  String email = 'me@example.com';
  Map<String, dynamic>? shop;
  final List<Map<String, dynamic>> mine = [];
  final List<Map<String, dynamic>> accounts = [];
  final List<Map<String, dynamic>> bookings = [];
  final List<Map<String, dynamic>> orders = [];
  final List<Map<String, dynamic>> payments = [];

  /// What to do once a payment arrives, by payment id.
  final Map<String, void Function()> _onPaid = {};

  static const plans = [
    {
      'id': 'starter',
      'name': 'Starter',
      'priceMinor': 600000,
      'maxProducts': 20,
      'maxDelivery': 2,
      'maxPromoted': 0,
      'bannerWeeks': 0
    },
    {
      'id': 'growth',
      'name': 'Growth',
      'priceMinor': 1500000,
      'maxProducts': 100,
      'maxDelivery': 5,
      'maxPromoted': 3,
      'bannerWeeks': 0
    },
    {
      'id': 'premier',
      'name': 'Premier',
      'priceMinor': 4000000,
      'maxProducts': null,
      'maxDelivery': 10,
      'maxPromoted': 10,
      'bannerWeeks': 4
    },
  ];

  /// The customer finishes, or gives up on, the latest payment.
  void settle({bool paid = true}) {
    final p = payments.last;
    p.addAll(paid
        ? {'status': 'paid', 'receipt': 'SGH7KQ2X1M'}
        : {'status': 'failed', 'message': 'The payment was cancelled.'});
    if (paid) _onPaid[p['id']]!();
  }

  http.Response _pay(Map<String, dynamic> body, int amount, String currency,
      void Function() onPaid) {
    final id = 'pay${payments.length}';
    payments.add({
      'id': id,
      'subject': 'Test',
      'method': body['method'],
      'phone': body['phone'],
      'amountMinor': amount,
      'currency': currency,
      'status': 'pending',
      'message': '',
      'receipt': '',
      if (body['method'] == 'pesapal') 'redirectUrl': 'https://pay.example/x',
      'paidAt': null,
    });
    _onPaid[id] = onPaid;
    return _reply(200, payments.last);
  }

  /// Every change the app asked for, as `METHOD path`.
  final List<String> changes = [];

  Marketplace marketplace() =>
      Marketplace(api: MarketApi(baseUrl: '', client: MockClient(_handle)));

  Future<http.Response> _handle(http.Request r) async {
    if (offline) throw http.ClientException('offline');
    final body = r.body.isEmpty
        ? <String, dynamic>{}
        : jsonDecode(r.body) as Map<String, dynamic>;
    final key = '${r.method} ${r.url.path}';
    if (r.method != 'GET') changes.add(key);
    bool approved(Map<String, dynamic> x) => x['status'] == 'approved';
    bool pending(Map<String, dynamic> x) => x['status'] == 'pending';
    switch (key) {
      case 'GET /v1/catalog':
        return _reply(200, {
          'shops': [...shops, if (shop != null && approved(shop!)) shop],
          'products': [...products, ...mine.where(approved)],
          'ads': ads,
          'plans': plans,
          'adPrices': {'hero': 300000, 'side': 150000, 'inline': 100000},
          'payments': ['mpesa', 'pesapal'],
        });
      case 'POST /v1/orders':
        final s = shops.firstWhere((s) => s['id'] == body['shopId']);
        final d = (s['delivery'] as List)
            .firstWhere((d) => (d as Map)['id'] == body['deliveryId']) as Map;
        final items = [
          for (final i in (body['items'] as List).cast<Map<String, dynamic>>())
            {
              ...products.firstWhere((p) => p['id'] == i['productId']),
              'quantity': i['quantity'],
            },
        ];
        orders.add({
          ...body,
          'id': 'o${orders.length}',
          'number': 1001 + orders.length,
          'shopName': s['name'],
          'items': items,
          'deliveryKind': d['kind'],
          'deliveryName': d['name'],
          'currency': 'KES',
          'subtotalMinor': 0,
          'deliveryMinor': d['feeMinor'],
          'status': 'unpaid',
          'createdAt': '2027-01-05T09:00:00Z',
          'payments': <Object>[],
        });
        return _reply(200, orders.last);
      case 'POST /v1/auth/login' || 'POST /v1/auth/register':
        return body['password'] == 'wrong'
            ? _reply(401, {'error': 'That email and password do not match.'})
            : _reply(200, {'token': 't'});
      case 'POST /v1/auth/forgot':
        return _reply(204);
      case 'POST /v1/auth/confirm':
        if (body['token'] != 'good') {
          return _reply(410, {'error': 'This link has expired.'});
        }
        mustConfirmEmail = false;
        return _reply(204);
      case 'POST /v1/auth/reset':
        return body['token'] == 'good'
            ? _reply(200, {'token': 't'})
            : _reply(410, {'error': 'This link has expired.'});
      case 'POST /v1/auth/logout':
        return _reply(204);
    }
    if (key.startsWith('GET /v1/orders/')) {
      return _reply(
          200, orders.firstWhere((o) => o['id'] == r.url.pathSegments.last));
    }
    if (key.startsWith('POST /v1/orders/')) {
      final o = orders.firstWhere((o) => o['id'] == r.url.pathSegments[2]);
      final amount = o['totalMinor'] as int;
      return _pay(body, amount, 'KES', () {
        o['status'] = 'paid';
        (o['payments'] as List).add({
          'method': body['method'],
          'receipt': 'SGH7KQ2X1M',
          'amountMinor': amount
        });
      });
    }
    if (key.startsWith('GET /v1/payments/')) {
      return _reply(
          200, payments.firstWhere((p) => p['id'] == r.url.pathSegments.last));
    }
    if (!sessionValid || r.headers['Authorization'] != 'Bearer t') {
      return _reply(401, {'error': 'Sign in to continue.'});
    }
    switch (key) {
      case 'POST /v1/auth/confirm/send':
        if (body['password'] == 'wrong') {
          return _reply(422, {'error': 'That password is not right.'});
        }
        email = body['email'] as String? ?? email;
        return _reply(204);
      case 'GET /v1/me':
        return _reply(200, {
          'email': email,
          'mustConfirmEmail': mustConfirmEmail,
          'isStaff': staff,
          'shop': shop,
          'products': mine,
          'ads': bookings,
          'accounts': accounts,
          'planPrices': {
            if (shop?['status'] == 'approved')
              for (final p in plans) p['id']: p['priceMinor'],
          },
          'bannerWeeks': shop?['plan'] == 'premier' ? 4 : 0,
        });
      case 'POST /v1/shop/plan':
        final plan = plans.firstWhere((p) => p['id'] == body['plan']);
        return _pay(
            body,
            plan['priceMinor'] as int,
            'KES',
            () => shop!.addAll(
                {'plan': plan['id'], 'planUntil': '2099-01-01', 'open': true}));
      case 'PUT /v1/shop/delivery':
        shop!['delivery'] = [
          for (final (i, o) in (body['options'] as List).indexed)
            {...o as Map, 'id': 'd$i', 'currency': shop!['currency']},
        ];
        return _reply(204);
      case 'GET /v1/shop/orders':
        return _reply(200, {'orders': orders});
      case 'POST /v1/ads/bookings':
        bookings.add({
          ...body,
          'id': 'ad${bookings.length}',
          'category': null,
          'status': 'pending',
          'priceMinor': 300000 * (body['weeks'] as int),
          'paid': false,
          'startsAt': null,
          'endsAt': null,
        });
        return _reply(204);
      case 'GET /v1/income':
        return _reply(200, {
          'stallMinor': 600000,
          'adsMinor': 300000,
          'payments': [
            {
              'id': 'x',
              'subject': 'Starter stall for Bean Co',
              'method': 'staff',
              'amountMinor': 600000,
              'currency': 'KES',
              'status': 'paid',
              'message': '',
              'receipt': 'BANK-1',
              'paidAt': '2027-01-05T09:00:00Z'
            }
          ]
        });
      case 'GET /v1/ads':
        return _reply(200, {
          'ads': [...ads, ...bookings]
        });
      case 'PUT /v1/shop':
        shop = {
          ...body,
          'id': 'my-shop',
          'color': '#0B5D3B',
          'status': 'pending',
          'open': false,
          'delivery': <Object>[],
          'payments': <Object>[],
        };
        return _reply(204);
      case 'PATCH /v1/shop':
        shop!.addAll(body);
        return _reply(204);
      case 'POST /v1/shop/products':
        if ((body['ingredients'] as String).contains('aspartame')) {
          return _reply(
              422, {'error': 'Not allowed in organic products: aspartame.'});
        }
        mine.add({
          ...body,
          'id': 'p${mine.length}',
          'shopId': 'my-shop',
          'shopName': shop!['name'],
          'oldPriceMinor': null,
          'sponsored': false,
          'status': 'pending'
        });
        return _reply(204);
      case 'GET /v1/review':
        return _reply(200, {
          'shops': [if (shop != null && pending(shop!)) shop],
          'products': mine.where(pending).toList(),
          'ads': bookings.where(pending).toList(),
          'unpaidShops': [
            if (shop != null && approved(shop!) && shop!['open'] == false) shop,
          ],
          'unpaidAds':
              bookings.where((a) => approved(a) && a['paid'] == false).toList(),
        });
    }
    if (key.startsWith('PUT /v1/shop/payments/')) {
      final method = r.url.pathSegments.last;
      accounts.add({'method': method, 'label': 'Till 123456', 'enabled': true});
      shop!['payments'] = [method];
      return _reply(204);
    }
    if (key.startsWith('PATCH /v1/shop/products/')) {
      mine.firstWhere((p) => p['id'] == r.url.pathSegments.last).addAll(body);
      return _reply(204);
    }
    if (key.startsWith('POST /v1/shop/orders/')) {
      orders.firstWhere((o) => o['id'] == r.url.pathSegments.last).addAll(body);
      return _reply(204);
    }
    if (key.endsWith('/pay')) {
      final ad = bookings.firstWhere((a) => a['id'] == r.url.pathSegments[3]);
      return _pay(body, ad['priceMinor'] as int, 'KES',
          () => ad.addAll({'paid': true, 'endsAt': '2099-01-01T00:00:00Z'}));
    }
    if (key.startsWith('POST /v1/review/')) {
      final status = body['approve'] == true ? 'approved' : 'rejected';
      if (r.url.path.contains('/shops/')) {
        shop!['status'] = status;
      } else if (r.url.path.contains('/ads/')) {
        bookings.firstWhere(
            (a) => a['id'] == r.url.pathSegments.last)['status'] = status;
      } else {
        mine.firstWhere((p) => r.url.path.endsWith('/${p['id']}'))['status'] =
            status;
      }
      return _reply(204);
    }
    if (key.startsWith('DELETE /v1/shop/products/')) {
      mine.removeWhere((p) => r.url.path.endsWith('/${p['id']}'));
      return _reply(204);
    }
    return _reply(404, {'error': 'There is nothing at this address.'});
  }

  http.Response _reply(int status, [Object? body]) => http.Response.bytes(
      body == null ? [] : utf8.encode(jsonEncode(body)), status);
}

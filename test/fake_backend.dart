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
      s.addAll({'status': 'approved', 'open': true});
    }
    for (final p in products) {
      p['status'] = 'approved';
    }
  }

  late final List<Map<String, dynamic>> shops, products, ads;
  bool offline = false;
  bool staff = true;
  bool sessionValid = true;
  Map<String, dynamic>? shop;
  final List<Map<String, dynamic>> mine = [];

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
        });
      case 'POST /v1/auth/login' || 'POST /v1/auth/register':
        return body['password'] == 'wrong'
            ? _reply(401, {'error': 'That email and password do not match.'})
            : _reply(200, {'token': 't'});
      case 'POST /v1/auth/logout':
        return _reply(204);
    }
    if (!sessionValid || r.headers['Authorization'] != 'Bearer t') {
      return _reply(401, {'error': 'Sign in to continue.'});
    }
    switch (key) {
      case 'GET /v1/me':
        return _reply(200, {
          'email': 'me@example.com',
          'isStaff': staff,
          'shop': shop,
          'products': mine,
        });
      case 'PUT /v1/shop':
        shop = {
          ...body,
          'id': 'my-shop',
          'color': '#0B5D3B',
          'status': 'pending',
          'open': false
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
        });
    }
    if (key.startsWith('POST /v1/review/')) {
      final status = body['approve'] == true ? 'approved' : 'rejected';
      if (r.url.path.contains('/shops/')) {
        shop!.addAll({'status': status, 'open': status == 'approved'});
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

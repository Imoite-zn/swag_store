import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:http/http.dart' as http;

/// The backend's address. Set it when building:
/// `flutter build web --dart-define=API_URL=https://api.example.com`.
/// The default is a backend running on your own computer, which the Android
/// emulator reaches at 10.0.2.2.
String get defaultApiUrl {
  const configured = String.fromEnvironment('API_URL');
  if (configured.isNotEmpty) return configured;
  final emulator = !kIsWeb && defaultTargetPlatform == TargetPlatform.android;
  return 'http://${emulator ? '10.0.2.2' : 'localhost'}:8080';
}

/// A failed request, with a message to show the person using the app.
class ApiException implements Exception {
  const ApiException(this.message, {this.status});

  final String message;

  /// Null when the backend could not be reached.
  final int? status;

  @override
  String toString() => message;
}

class MarketApi {
  MarketApi({String? baseUrl, http.Client? client})
      : _base = baseUrl ?? defaultApiUrl,
        _client = client ?? http.Client();

  final String _base;
  final http.Client _client;

  /// Sent with every request once someone is signed in.
  String? token;

  Future<Map<String, dynamic>> send(String method, String path,
      [Map<String, dynamic>? body]) async {
    final request = http.Request(method, Uri.parse('$_base$path'));
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['Content-Type'] = 'application/json';
      request.body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 20));
    } on Exception {
      throw const ApiException(
          'Can’t reach the store. Check your connection and try again.');
    }
    Map<String, dynamic> reply;
    try {
      final text = utf8.decode(response.bodyBytes);
      reply = text.isEmpty ? {} : jsonDecode(text) as Map<String, dynamic>;
    } on Object {
      throw ApiException('The store sent a reply we couldn’t read. Try again.',
          status: response.statusCode);
    }
    if (response.statusCode >= 400) {
      throw ApiException(
          reply['error'] as String? ?? 'Something went wrong. Try again.',
          status: response.statusCode);
    }
    return reply;
  }
}

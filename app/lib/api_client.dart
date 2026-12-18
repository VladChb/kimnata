import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

class ApiException implements Exception {
  const ApiException(this.code);

  final String code;

  @override
  String toString() => code;
}

/// Результат входу або реєстрації.
typedef LoginResult = ({String token, String email});

/// HTTP-запити до сервера. Опис: docs/PROTOCOL.md.
class ApiClient {
  ApiClient([http.Client? client]) : _client = client ?? http.Client();

  final http.Client _client;

  Future<LoginResult> register(String url, String email, String password) =>
      _enter('$url/auth/register', email, password);

  Future<LoginResult> login(String url, String email, String password) =>
      _enter('$url/auth/login', email, password);

  /// Перевіряє, що токен ще діє. Інакше кидає ApiException('unauthorized').
  Future<void> checkToken(String url, String token) =>
      _send('GET', '$url/auth/me', token: token);

  Future<void> logout(String url, String token) =>
      _send('POST', '$url/auth/logout', token: token);

  Future<LoginResult> _enter(String url, String email, String password) async {
    final reply = await _send(
      'POST',
      url,
      body: {'email': email, 'password': password},
    );
    return switch (reply) {
      {'token': final String token, 'user': {'email': final String email}} => (
        token: token,
        email: email,
      ),
      _ => throw const ApiException('internal_error'),
    };
  }

  Future<Object?> _send(
    String method,
    String url, {
    String? token,
    Map<String, Object>? body,
  }) async {
    final request = http.Request(method, Uri.parse(url));
    if (token != null) request.headers['authorization'] = 'Bearer $token';
    if (body != null) {
      request.headers['content-type'] = 'application/json';
      request.body = jsonEncode(body);
    }

    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(const Duration(seconds: 10));
    } on TimeoutException {
      throw const ApiException('server_unavailable');
    } on http.ClientException {
      throw const ApiException('server_unavailable');
    }

    final data = _decode(response);
    if (response.statusCode < 300) return data;
    throw ApiException(switch (data) {
      {'error': final String code} => code,
      _ => 'internal_error',
    });
  }

  Object? _decode(http.Response response) {
    try {
      return jsonDecode(utf8.decode(response.bodyBytes));
    } on FormatException {
      // Відповідь без вмісту або не від нашого сервера.
      return null;
    }
  }
}

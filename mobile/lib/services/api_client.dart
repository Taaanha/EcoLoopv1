import 'dart:convert';
import 'dart:typed_data';

import 'package:http/http.dart' as http;

class ApiClient {
  ApiClient(String baseUrl, {http.Client? client})
    : baseUrl = baseUrl.replaceFirst(RegExp(r'/$'), ''),
      _client = client ?? http.Client();
  final String baseUrl;
  final http.Client _client;

  Future<Map<String, dynamic>> get(String path, {String? token}) async =>
      _decode(await _client.get(_uri(path), headers: _headers(token)));

  Future<Map<String, dynamic>> post(
    String path,
    Map<String, dynamic> body, {
    String? token,
  }) async => _decode(
    await _client.post(
      _uri(path),
      headers: {..._headers(token), 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
  );

  Future<Map<String, dynamic>> patch(
    String path,
    Map<String, dynamic> body, {
    String? token,
  }) async => _decode(
    await _client.patch(
      _uri(path),
      headers: {..._headers(token), 'Content-Type': 'application/json'},
      body: jsonEncode(body),
    ),
  );

  Future<Map<String, dynamic>> classify({
    required Uint8List bytes,
    required String filename,
    String? category,
    String? token,
  }) async {
    final request = http.MultipartRequest('POST', _uri('/api/waste/classify'))
      ..files.add(
        http.MultipartFile.fromBytes('image', bytes, filename: filename),
      );
    if (category != null) request.fields['category'] = category;
    if (token != null) request.headers['Authorization'] = 'Bearer $token';
    final streamed = await _client.send(request);
    return _decode(await http.Response.fromStream(streamed));
  }

  Uri _uri(String path) => Uri.parse('$baseUrl$path');
  Map<String, String> _headers(String? token) => {
    if (token != null) 'Authorization': 'Bearer $token',
  };

  Map<String, dynamic> _decode(http.Response response) {
    dynamic payload;
    try {
      payload = jsonDecode(response.body);
    } on FormatException {
      payload = response.body;
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      final message = payload is Map<String, dynamic>
          ? (payload['detail'] ?? payload['message'] ?? 'Request failed')
          : 'Request failed (${response.statusCode})';
      throw ApiException('$message');
    }
    if (payload is Map<String, dynamic>) return payload;
    throw const ApiException('The API returned an unexpected response.');
  }
}

class ApiException implements Exception {
  const ApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

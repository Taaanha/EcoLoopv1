import 'dart:convert';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:mobile/services/api_client.dart';

void main() {
  test('GET sends the Supabase session bearer token to FastAPI', () async {
    String? authorization;
    final client = MockClient((request) async {
      authorization = request.headers['authorization'];
      return http.Response(jsonEncode({'status': 'ok'}), 200);
    });
    final api = ApiClient('http://localhost:8000/', client: client);
    expect(await api.get('/health', token: 'session-token'), {'status': 'ok'});
    expect(authorization, 'Bearer session-token');
  });

  test('multipart image is sent with selected waste category', () async {
    final client = MockClient((request) async {
      expect(request.method, 'POST');
      expect(request.url.path, '/api/waste/classify');
      final text = request.body;
      expect(text, contains('Organic'));
      expect(text, contains('scraps.png'));
      return http.Response(jsonEncode({'mode': 'manual_demo'}), 200);
    });
    final api = ApiClient('http://localhost:8000', client: client);
    final result = await api.classify(
      bytes: Uint8List.fromList([1, 2, 3]),
      filename: 'scraps.png',
      category: 'Organic',
    );
    expect(result['mode'], 'manual_demo');
  });

  test(
    'AI classification supports prediction without a preselected category',
    () async {
      final client = MockClient((request) async {
        expect(request.method, 'POST');
        expect(request.url.path, '/api/waste/classify');
        expect(request.body, isNot(contains('name="category"')));
        return http.Response(
          jsonEncode({
            'mode': 'vision_transformer',
            'model_category': 'Green-Glass',
            'confidence': 0.91,
            'ecoloop_category': null,
            'requires_manual_confirmation': true,
          }),
          200,
        );
      });
      final api = ApiClient('http://localhost:8000', client: client);
      final result = await api.classify(
        bytes: Uint8List.fromList([1, 2, 3]),
        filename: 'jar.png',
      );
      expect(result['model_category'], 'Green-Glass');
      expect(result['ecoloop_category'], isNull);
      expect(result['requires_manual_confirmation'], isTrue);
    },
  );

  test('FastAPI validation errors are surfaced to the user', () async {
    final api = ApiClient(
      'http://localhost:8000',
      client: MockClient(
        (_) async => http.Response(
          jsonEncode({'detail': 'Choose a supported category'}),
          422,
        ),
      ),
    );
    expect(() => api.get('/api/dashboard'), throwsA(isA<ApiException>()));
  });
}

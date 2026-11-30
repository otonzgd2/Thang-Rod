import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:money_anywhere/api.dart';

void main() {
  test('JSON client sends device and idempotency headers to the API', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    final api = Api(
      baseUrl: 'http://127.0.0.1:${server.port}',
      deviceId: 'test-device',
    );
    addTearDown(api.close);

    server.listen((request) async {
      final payload = jsonDecode(await utf8.decoder.bind(request).join());
      request.response
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'device': request.headers.value('X-Device-Id'),
            'idempotency': request.headers.value('Idempotency-Key'),
            'path': request.uri.path,
            'payload': payload,
          }),
        );
      await request.response.close();
    });

    final result = await api.send(
      'POST',
      '/v1/sample',
      body: {'x': 1},
      headers: {'Idempotency-Key': 'sample-key'},
    );
    expect(result, {
      'device': 'test-device',
      'idempotency': 'sample-key',
      'path': '/v1/sample',
      'payload': {'x': 1},
    });
    await expectLater(
      api.get('https://example.invalid/v1/sample'),
      throwsArgumentError,
    );
  });

  test('refused connection becomes a retryable ApiException', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    final port = server.port;
    await server.close(force: true);
    final api = Api(baseUrl: 'http://127.0.0.1:$port', deviceId: 'test-device');
    addTearDown(api.close);
    await expectLater(
      api.get('/v1/health'),
      throwsA(
        isA<ApiException>()
            .having((e) => e.code, 'code', 'NETWORK')
            .having((e) => e.outcomeUnknown, 'outcomeUnknown', isTrue),
      ),
    );
  });

  test('error body maps to ApiException with the server message', () async {
    final server = await HttpServer.bind(InternetAddress.loopbackIPv4, 0);
    addTearDown(() => server.close(force: true));
    server.listen((request) async {
      request.response
        ..statusCode = 409
        ..headers.contentType = ContentType.json
        ..write(
          jsonEncode({
            'code': 'CONFLICT',
            'message': 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก',
            'status': 409,
            'retryable': false,
            'requestId': 'r1',
          }),
        );
      await request.response.close();
    });
    final api = Api(
      baseUrl: 'http://127.0.0.1:${server.port}',
      deviceId: 'test-device',
    );
    addTearDown(api.close);
    await expectLater(
      api.send('POST', '/v1/ai/conversations/c/actions/a', body: {}),
      throwsA(
        isA<ApiException>()
            .having((e) => e.status, 'status', 409)
            .having((e) => e.outcomeUnknown, 'outcomeUnknown', isFalse)
            .having((e) => e.message, 'message', 'ประกาศนี้ปิดรับแล้ว ไม่ได้บันทึก'),
      ),
    );
  });
}

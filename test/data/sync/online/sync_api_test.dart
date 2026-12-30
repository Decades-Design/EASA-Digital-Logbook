import 'dart:io';

import 'package:easa_digital_log/data/sync/online/sync_api.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';

/// The rest is tested against the real server: test/server/.
void main() {
  Future<Object?> answering(Future<http.Response> Function() answer) async {
    final api = SyncApi(
      Uri.parse('https://example.com'),
      client: MockClient((_) => answer()),
    );
    try {
      return await api.call('GET', '/api/health');
    } on Exception catch (error) {
      return error;
    }
  }

  test('anything that only means "later" is offline', () async {
    for (final answer in [
      () async => throw http.ClientException('no route'),
      () async => http.Response('down for maintenance', 503),
      () async => http.Response('<html>Welcome to our Wi-Fi</html>', 200),
    ]) {
      expect(await answering(answer), isA<SyncOffline>());
    }
  });

  test('no connection at all is offline', () async {
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final port = free.port;
    await free.close();
    final api = SyncApi(Uri.parse('http://127.0.0.1:$port'));
    await expectLater(
      api.call('GET', '/api/health'),
      throwsA(isA<SyncOffline>()),
    );
    api.close();
  });

  test(
    'tells a lapsed sign-in, too many requests and a refusal apart',
    () async {
      expect(
        await answering(() async => http.Response('{}', 401)),
        isA<SyncSignInNeeded>(),
      );
      expect(
        await answering(() async => http.Response('{}', 429)),
        isA<SyncTooOften>(),
      );
      expect(
        await answering(() async => http.Response('{}', 409)),
        isA<SyncRefused>().having((r) => r.status, 'status', 409),
      );
    },
  );

  test('sends nothing over an open connection', () {
    expect(() => SyncApi(Uri.parse('http://example.com')), throwsArgumentError);
  });
}

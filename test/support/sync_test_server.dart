import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:easa_digital_log/data/sync/crypto/account_keys.dart';
import 'package:easa_digital_log/data/sync/crypto/locked_sync_server.dart';

/// The server in server/, running for a test with an inbox for its emails.
class SyncTestServer {
  SyncTestServer._(this._process, this._mail, this._folder, this.url);

  /// Needs the PocketBase program at [program]. See server/README.md.
  static Future<SyncTestServer> start(String program) async {
    final folder = await Directory.systemTemp.createTemp('sync_server');
    final options = ['--dir', '${folder.path}/data'];
    final here = [
      '--hooksDir=${Directory.current.path}/server/pb_hooks',
      '--migrationsDir=${Directory.current.path}/server/pb_migrations',
      '--hooksWatch=false',
      '--automigrate=false',
    ];
    final mail = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final free = await ServerSocket.bind(InternetAddress.loopbackIPv4, 0);
    final address = '127.0.0.1:${free.port}';
    await free.close();
    final made = await Process.run(program, [
      'superuser',
      'upsert',
      _superuser,
      _superuser,
      ...options,
      ...here,
    ]);
    if (made.exitCode != 0) throw StateError('${made.stdout}${made.stderr}');
    final process = await Process.start(program, [
      'serve',
      '--http=$address',
      ...options,
      ...here,
    ]);
    unawaited(process.stdout.drain<void>());
    unawaited(stderr.addStream(process.stderr));
    final server = SyncTestServer._(process, mail, folder, 'http://$address');
    mail.listen(server._receiveMail);
    for (var attempt = 0; ; attempt++) {
      try {
        await server.call('GET', '/api/health');
        break;
      } on SocketException {
        if (attempt > 100) rethrow;
        await Future<void>.delayed(const Duration(milliseconds: 100));
      }
    }
    final signedIn = await server.call(
      'POST',
      '/api/collections/_superusers/auth-with-password',
      body: {'identity': _superuser, 'password': _superuser},
    );
    server._superuserToken = signedIn['token'] as String;
    await server.asSuperuser('PATCH', '/api/settings', {
      'smtp': {'enabled': true, 'host': '127.0.0.1', 'port': mail.port},
      'rateLimits': {'enabled': false},
    });
    return server;
  }

  static const _superuser = 'owner@example.com';

  final Process _process;
  final ServerSocket _mail;
  final Directory _folder;
  final String url;
  late final String _superuserToken;
  final _http = HttpClient();

  /// Every email the server has sent, oldest first.
  final inbox = <({String to, String text})>[];

  Future<void> stop() async {
    _http.close(force: true);
    _process.kill();
    await _process.exitCode;
    await _mail.close();
    await _folder.delete(recursive: true);
  }

  Future<Map<String, Object?>> call(
    String method,
    String path, {
    Object? body,
    String? token,
    String? proof,
  }) async {
    final request = await _http.openUrl(method, Uri.parse('$url$path'));
    if (token != null) request.headers.set('Authorization', token);
    if (proof != null) request.headers.set('Logbook-Proof', proof);
    if (body != null) {
      request.headers.contentType = ContentType.json;
      request.add(utf8.encode(jsonEncode(body)));
    }
    final response = await request.close();
    final text = await utf8.decodeStream(response);
    if (response.statusCode >= 300) throw Refused(response.statusCode, text);
    return text.isEmpty
        ? {}
        : (jsonDecode(text) as Map).cast<String, Object?>();
  }

  Future<Map<String, Object?>> asSuperuser(
    String method,
    String path, [
    Object? body,
  ]) => call(method, path, body: body, token: _superuserToken);

  /// The rows of a collection, as the server's owner sees them.
  Future<List<Map<String, Object?>>> rows(String collection) async {
    final page = await asSuperuser(
      'GET',
      '/api/collections/$collection/records?perPage=1000',
    );
    return (page['items']! as List).cast<Map<String, Object?>>();
  }

  /// The next email to [to] that [inbox] doesn't have at [from] yet.
  Future<String> mailTo(String to, {required int from}) async {
    for (var attempt = 0; attempt < 100; attempt++) {
      for (final mail in inbox.skip(from)) {
        if (mail.to == to) return mail.text;
      }
      await Future<void>.delayed(const Duration(milliseconds: 50));
    }
    throw StateError('No email to $to');
  }

  void _receiveMail(Socket socket) {
    var to = '';
    StringBuffer? data;
    socket.write('220 test\r\n');
    socket
        .cast<List<int>>()
        .transform(utf8.decoder)
        .transform(const LineSplitter())
        .listen((line) {
          if (data case final text?) {
            if (line != '.') {
              text.writeln(line);
              return;
            }
            inbox.add((to: to, text: '$text'));
            data = null;
          } else if (line.startsWith('RCPT TO:<')) {
            to = line.substring(9, line.indexOf('>'));
          } else if (line == 'DATA') {
            data = StringBuffer();
            socket.write('354 go on\r\n');
            return;
          } else if (line == 'QUIT') {
            socket.write('221 bye\r\n');
            unawaited(socket.close());
            return;
          }
          socket.write('250 ok\r\n');
        }, onError: (_) {});
  }
}

class Refused implements Exception {
  Refused(this.status, this.answer);

  final int status;
  final String answer;

  @override
  String toString() => 'Refused: $status $answer';
}

/// One device's connection to an online logbook, as the app will need it.
class TestConnection implements LockedServer {
  TestConnection(this._server, this.token, AccountKeys keys)
    : logbook = keys.account,
      proof = base64Encode(keys.proof);

  final SyncTestServer _server;
  final String token;
  final String logbook;
  final String proof;

  /// What the server's numbers were counted in when last asked.
  String? _epoch;

  Future<Map<String, Object?>> _call(
    String method,
    String path, [
    Object? body,
  ]) => _server.call(
    method,
    '/api/sync/logbooks/$logbook/$path',
    body: body,
    token: token,
    proof: proof,
  );

  @override
  Future<LockedDownload> download({required int after}) async {
    final records = <String, LockedRecord>{};
    for (var from = after; ;) {
      final page = await _call('GET', 'records?after=$from');
      for (final row
          in (page['records']! as List).cast<Map<String, Object?>>()) {
        from = row['sequence']! as int;
        final name = row['name']! as String;
        records[name] = LockedRecord(
          id: name,
          after: row['after']! as int,
          box: base64Decode(row['box']! as String),
        );
      }
      if (page['more']! as bool) continue;
      return (
        account: logbook,
        epoch: _epoch = page['epoch']! as String,
        sequence: page['sequence']! as int,
        records: records.values.toList(),
      );
    }
  }

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<LockedRecord> records,
  }) async {
    try {
      final answer = await _call('POST', 'records', {
        'expected': expectedSequence,
        'epoch': _epoch,
        'records': [
          for (final record in records)
            {'name': record.id, 'box': base64Encode(record.box)},
        ],
      });
      return answer['sequence']! as int;
    } on Refused catch (error) {
      if (error.status == 409) return null;
      rethrow;
    }
  }
}

import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../crypto/locked_sync_server.dart';

/// The server can't be reached or isn't working. Everything stays as it is on
/// the device, and trying again later is all there is to do.
class SyncOffline implements Exception {}

/// The sign-in is no longer valid: the password was changed on another device,
/// or it was too long ago.
class SyncSignInNeeded implements Exception {}

/// Asked too often. Works again after a few minutes.
class SyncTooOften implements Exception {}

/// Another device started a new online copy in place of this one.
class SyncReplaced implements Exception {}

/// The server doesn't accept the request.
class SyncRefused implements Exception {
  SyncRefused(this.status, this.answer);

  final int status;
  final String answer;

  @override
  String toString() => 'SyncRefused: $status $answer';
}

/// Requests to the server in server/. The only code in the app that goes
/// online, and only for a pilot who turned syncing on.
class SyncApi {
  SyncApi(this.address, {http.Client? client})
    : _client = client ?? http.Client() {
    // The sign-in secret and the token go over this connection.
    if (address.scheme != 'https' &&
        !{'localhost', '127.0.0.1'}.contains(address.host)) {
      throw ArgumentError.value(address, 'address', 'Not https');
    }
  }

  final Uri address;
  final http.Client _client;

  static const _timeout = Duration(seconds: 60);

  Future<Map<String, Object?>> call(
    String method,
    String path, {
    Map<String, String>? query,
    Object? body,
    String? token,
    String? proof,
  }) async {
    final request = http.Request(
      method,
      address.replace(path: path, queryParameters: query),
    );
    if (token != null) request.headers['Authorization'] = token;
    if (proof != null) request.headers['Logbook-Proof'] = proof;
    if (body != null) {
      request
        ..headers['Content-Type'] = 'application/json'
        ..body = jsonEncode(body);
    }
    final http.Response response;
    try {
      response = await _client
          .send(request)
          .then(http.Response.fromStream)
          .timeout(_timeout);
    } on http.ClientException {
      throw SyncOffline();
    } on TimeoutException {
      throw SyncOffline();
    }
    final text = utf8.decode(response.bodyBytes, allowMalformed: true);
    switch (response.statusCode) {
      case 401:
        throw SyncSignInNeeded();
      case 429:
        throw SyncTooOften();
      case >= 500:
        throw SyncOffline();
      case >= 300:
        throw SyncRefused(response.statusCode, text);
    }
    if (text.isEmpty) return const {};
    try {
      return (jsonDecode(text) as Map).cast<String, Object?>();
    } on FormatException {
      // A sign-in page of a hotel's Wi-Fi, for example.
      throw SyncOffline();
    }
  }

  void close() => _client.close();
}

/// One online logbook, for a device that is signed in and has its key.
class OnlineLogbook implements LockedServer {
  OnlineLogbook(
    this._api, {
    required this.id,
    required this.token,
    required this.proof,
  });

  final SyncApi _api;
  final String id;
  final String token;
  final String proof;

  /// What the server's numbers were counted in when last asked.
  String? get epoch => _epoch;
  String? _epoch;

  String get _path => '/api/sync/logbooks/$id/records';

  @override
  Future<LockedDownload> download({required int after}) async {
    // By name, because one that changes between two pages comes twice.
    final records = <String, LockedRecord>{};
    for (var from = after; ;) {
      final page = await _api.call(
        'GET',
        _path,
        query: {'after': '$from'},
        token: token,
        proof: proof,
      );
      if (page['closed']! as bool) throw SyncReplaced();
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
        account: id,
        epoch: _epoch = page['epoch']! as String,
        sequence: page['sequence']! as int,
        records: records.values.toList(),
      );
    }
  }

  static List<Object> encode(List<LockedRecord> records) => [
    for (final record in records)
      {'name': record.id, 'box': base64Encode(record.box)},
  ];

  @override
  Future<int?> upload({
    required int expectedSequence,
    required List<LockedRecord> records,
  }) async {
    try {
      final answer = await _api.call(
        'POST',
        _path,
        body: {
          'expected': expectedSequence,
          'epoch': _epoch,
          'records': encode(records),
        },
        token: token,
        proof: proof,
      );
      return answer['sequence']! as int;
    } on SyncRefused catch (refused) {
      if (refused.status == 409) return null;
      rethrow;
    }
  }
}

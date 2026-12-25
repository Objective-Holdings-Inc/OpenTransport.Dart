// The VM side of the browser WebSocket injected-base-address test (`browser_connect_test.dart`).
//
// Reads the host-injected `ws://` URI from `OT_WS_TEST_BROWSER_HOST` (provided by
// `Scripts/ws_base_address_harness.dart --browser`), resets host observations, forwards the URI to
// the browser page, waits for the page to finish, and returns the host's observed upgrade path,
// offered protocol, and browser `Origin` header.
import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:open_transport/session.dart';
import 'package:stream_channel/stream_channel.dart';

const String _browserHostEnv = 'OT_WS_TEST_BROWSER_HOST';

Uri _controlUri(Uri wsUrl, String path) =>
    wsUrl.replace(scheme: wsUrl.scheme == 'wss' ? 'https' : 'http', path: path);

Future<void> _resetHost(Uri wsUrl) async {
  final client = HttpClient();
  try {
    final request = await client.postUrl(_controlUri(wsUrl, '/__reset'));
    final response = await request.close();
    if (response.statusCode != HttpStatus.noContent) {
      throw StateError(
        'browser test host reset failed with status ${response.statusCode}',
      );
    }
    await response.drain<void>();
  } finally {
    client.close();
  }
}

Future<Map<String, Object?>> _readObservations(Uri wsUrl) async {
  final client = HttpClient();
  try {
    final request = await client.getUrl(_controlUri(wsUrl, '/__observations'));
    final response = await request.close();
    if (response.statusCode != HttpStatus.ok) {
      throw StateError(
        'browser test host observations failed with status ${response.statusCode}',
      );
    }
    final body = await response.transform(utf8.decoder).join();
    return jsonDecode(body) as Map<String, Object?>;
  } finally {
    client.close();
  }
}

Future<void> hybridMain(StreamChannel<Object?> channel, Object? message) async {
  final raw = Platform.environment[_browserHostEnv];
  if (raw == null || raw.trim().isEmpty) {
    channel.sink.add({
      'error':
          '$_browserHostEnv is not set. Run this test via the injected-base-address harness:\n'
          '  dart Scripts/ws_base_address_harness.dart --browser',
    });
    await channel.sink.close();
    return;
  }

  final Uri hostUri;
  try {
    hostUri = BaseAddress.resolve(configured: raw);
    await _resetHost(hostUri);
  } on BaseAddressException catch (error) {
    channel.sink.add({'error': error.toString()});
    await channel.sink.close();
    return;
  } on SocketException catch (error) {
    channel.sink.add({'error': 'could not reach injected host: $error'});
    await channel.sink.close();
    return;
  } on HttpException catch (error) {
    channel.sink.add({'error': 'could not reset injected host: $error'});
    await channel.sink.close();
    return;
  } on StateError catch (error) {
    channel.sink.add({'error': error.message});
    await channel.sink.close();
    return;
  }

  channel.sink.add({'baseAddress': raw});

  final commands = StreamIterator<Object?>(channel.stream);
  try {
    if (!await commands.moveNext()) {
      return;
    }
    final observations = await _readObservations(hostUri);
    channel.sink.add({
      'paths': observations['paths'],
      'protocols': observations['protocols'],
      'origins': observations['origins'],
    });
  } finally {
    await commands.cancel();
    await channel.sink.close();
  }
}

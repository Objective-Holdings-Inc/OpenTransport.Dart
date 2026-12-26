@TestOn('vm')
library;

import 'dart:async';
import 'dart:convert';

import 'package:stream_channel/stream_channel.dart';
import 'package:test/test.dart';

import 'support/live_browser_ws_host.dart'
    show
        BoundedPipeCapture,
        driverPipeMaxBytes,
        hostPipeMaxBytes,
        hybridMain,
        validateBrowserOrigin;

void main() {
  group('validateBrowserOrigin', () {
    test('accepts canonical http and https origins', () {
      const custom = 8443;
      expect(validateBrowserOrigin('https://app.example'), isNull);
      expect(validateBrowserOrigin('http://app.example'), isNull);
      expect(validateBrowserOrigin('https://app.example:$custom'), isNull);
      expect(validateBrowserOrigin('http://app.example:$custom'), isNull);
      expect(validateBrowserOrigin('http://[2001:db8::1]'), isNull);
    });

    test('refuses missing, non-string, whitespace, or non-ASCII origins', () {
      expect(validateBrowserOrigin(null), isNotNull);
      expect(validateBrowserOrigin(''), isNotNull);
      expect(validateBrowserOrigin(42), isNotNull);
      expect(validateBrowserOrigin(' https://app.example'), isNotNull);
      expect(validateBrowserOrigin('https://app.example '), isNotNull);
      expect(validateBrowserOrigin('https://app.example --extra'), isNotNull);
      expect(validateBrowserOrigin('https://app.example\n'), isNotNull);
      expect(validateBrowserOrigin('https://app.example\u007F'), isNotNull);
      expect(validateBrowserOrigin('https://äpp.example'), isNotNull);
    });

    test('refuses non-canonical or non-origin URIs', () {
      const httpDefault = 80;
      const httpsDefault = 443;
      for (final bad in [
        'ftp://app.example',
        'ws://app.example',
        'javascript:alert(1)',
        '--allow-origin',
        'https://',
        'https://user@app.example',
        'https://app.example/',
        'https://app.example/path',
        'https://app.example?a=1',
        'https://app.example#frag',
        'https://APP.EXAMPLE',
        'HTTP://app.example',
        'http://app.example:$httpDefault',
        'https://app.example:$httpsDefault',
        'http://example.test:0',
        'https://example.test:0',
        'http://[2001:DB8::1]',
      ]) {
        expect(validateBrowserOrigin(bad), isNotNull, reason: bad);
      }
    });

    test('error messages do not echo raw origin or userinfo credentials', () {
      final error = validateBrowserOrigin('https://user:secret@example.test');
      expect(error, isNotNull);
      expect(error, isNot(contains('secret')));
      expect(error, isNot(contains('user')));
    });
  });

  group('hybridMain origin guard', () {
    test('refuses invalid origin with error without spawning dotnet', () async {
      final controller = StreamChannelController<Object?>();
      await hybridMain(controller.local, 'https://app.example/path');
      final reply =
          await controller.foreign.stream.first as Map<Object?, Object?>;
      expect(reply['error'], isA<String>());
      expect(reply['skip'], isNull);
      await controller.local.sink.close();
      await controller.foreign.sink.close();
    });
  });

  group('BoundedPipeCapture', () {
    test('constants match documented per-pipe limits', () {
      expect(hostPipeMaxBytes, 256 * 1024);
      expect(driverPipeMaxBytes, 1024 * 1024);
    });

    test('drain buffers up to maxBytes cleanly', () async {
      var killed = 0;
      final source = StreamController<List<int>>();
      final capture = BoundedPipeCapture(
        name: 'stdout',
        maxBytes: 10,
        onOverflow: () => killed++,
      )..drain(source.stream);
      source
        ..add(utf8.encode('hello'))
        ..add(utf8.encode('world'));
      await source.close();
      await capture.done;
      expect(capture.overflowed, isFalse);
      expect(capture.overflowError, isNull);
      expect(capture.capturedBytes, 10);
      expect(capture.text, 'helloworld');
      expect(killed, 0);
    });

    test(
      'drain stops appending and fires onOverflow once on overflow',
      () async {
        var killed = 0;
        final source = StreamController<List<int>>();
        final capture = BoundedPipeCapture(
          name: 'stdout',
          maxBytes: 5,
          onOverflow: () => killed++,
        )..drain(source.stream);
        source
          ..add(utf8.encode('1234'))
          ..add(utf8.encode('5678'))
          ..add(utf8.encode('9999'));
        await source.close();
        await capture.done;
        expect(capture.overflowed, isTrue);
        expect(capture.overflowError, contains('5'));
        expect(capture.capturedBytes, 4);
        expect(capture.text, '1234');
        expect(killed, 1);
      },
    );

    test('watch forwards chunks and emits StateError on overflow', () async {
      var killed = 0;
      final source = StreamController<List<int>>();
      final capture = BoundedPipeCapture(
        name: 'stdout',
        maxBytes: 4,
        onOverflow: () => killed++,
      );
      final watched = capture.watch(source.stream);
      final received = <String>[];
      Object? caught;
      final sub = watched.listen(
        (chunk) => received.add(utf8.decode(chunk)),
        onError: (Object error) => caught = error,
      );
      source
        ..add(utf8.encode('ab'))
        ..add(utf8.encode('cde'));
      await capture.done;
      await sub.cancel();
      await source.close();
      expect(received, ['ab']);
      expect(caught, isA<StateError>());
      expect(killed, 1);
    });
  });
}

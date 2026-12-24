import 'dart:convert';
import 'dart:io';

import 'package:bookmarks/features/bookmarks/data/metadata_fetch_service.dart';
import 'package:bookmarks/server/hosted_library.dart';
import 'package:bookmarks/server/request_guard.dart';
import 'package:bookmarks/server/server_app.dart';
import 'package:bookmarks/server/static_site.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:http/http.dart' as http;
import 'package:http/testing.dart';
import 'package:shelf/shelf_io.dart' as shelf_io;

void main() {
  group('isCrossSite', () {
    test('trusts Sec-Fetch-Site when present', () {
      expect(isCrossSite({'sec-fetch-site': 'same-origin'}), isFalse);
      expect(isCrossSite({'sec-fetch-site': 'none'}), isFalse);
      expect(isCrossSite({'sec-fetch-site': 'cross-site'}), isTrue);
      expect(isCrossSite({'sec-fetch-site': 'same-site'}), isTrue);
    });

    test('compares Origin with the host on plain HTTP', () {
      expect(isCrossSite({'host': 'nas:8080'}), isFalse);
      expect(
        isCrossSite({'host': 'nas:8080', 'origin': 'http://nas:8080'}),
        isFalse,
      );
      expect(
        isCrossSite({'host': 'nas:8080', 'origin': 'http://evil.example'}),
        isTrue,
      );
      expect(isCrossSite({'host': 'nas:8080', 'origin': 'null'}), isTrue);
      expect(
        isCrossSite({
          'host': 'app:8080',
          'x-forwarded-host': 'marks.example',
          'origin': 'http://marks.example',
        }),
        isFalse,
      );
    });
  });

  group('server', () {
    late Directory dir;
    late HostedLibrary library;
    late HttpServer server;
    late Uri base;

    setUp(() async {
      dir = await Directory.systemTemp.createTemp('server_app_test');
      final web = await Directory('${dir.path}/web/assets').create(
        recursive: true,
      );
      await File('${web.parent.path}/index.html').writeAsString('<p>app</p>');
      await File('${web.path}/a.js').writeAsString('a');
      library = await HostedLibrary.open(File('${dir.path}/b.sqlite'));
      server = await shelf_io.serve(
        buildServerApp(
          library: library,
          metadata: MetadataFetchService(
            client: MockClient(
              (_) async => http.Response(
                '<html><head><title>Hello</title></head></html>',
                200,
                headers: {'content-type': 'text/html'},
              ),
            ),
          ),
          site: await staticSite(web.parent),
          fontClient: MockClient(
            (request) async => http.Response(request.url.toString(), 200),
          ),
        ),
        InternetAddress.loopbackIPv4,
        0,
      );
      base = Uri.parse('http://127.0.0.1:${server.port}/');
    });

    tearDown(() async {
      await server.close(force: true);
      await library.close();
      await dir.delete(recursive: true);
    });

    test('serves the site and revalidates by content', () async {
      final first = await http.get(base);
      expect(first.body, '<p>app</p>');
      expect(first.headers['cache-control'], 'no-cache');
      final again = await http
          .get(base, headers: {'if-none-match': first.headers['etag']!});
      expect(again.statusCode, 304);
      expect((await http.get(base.resolve('assets/a.js'))).body, 'a');
    });

    test('does not serve files outside the site', () async {
      for (final path in ['b.sqlite', '%2e%2e/b.sqlite', '..%2fb.sqlite']) {
        final response = await http.get(Uri.parse('$base$path'));
        expect(response.statusCode, isNot(200), reason: path);
      }
    });

    test('proxies only font files', () async {
      final font = await http.get(base.resolve('fonts/noto/v1/a-B_0.1.woff2'));
      expect(font.body, 'https://fonts.gstatic.com/s/noto/v1/a-B_0.1.woff2');
      for (final path in ['fonts/x', 'fonts/a/v1/%2e%2e/x.woff2']) {
        final response = await http.get(Uri.parse('$base$path'));
        expect(response.statusCode, 404, reason: path);
      }
    });

    test('answers the API', () async {
      expect((await http.get(base.resolve('healthz'))).statusCode, 200);
      final search = await http.get(base.resolve('api/bookmarks?q=x&limit=-1'));
      expect(jsonDecode(search.body), {'bookmarks': <Object?>[]});
      final metadata = await http
          .get(base.resolve('api/metadata?url=https%3A%2F%2Fx.example'));
      expect((jsonDecode(metadata.body) as Map)['title'], 'Hello');
    });

    test('refuses a database socket from another site', () async {
      final url = base.replace(scheme: 'ws', path: 'db').toString();
      await expectLater(
        WebSocket.connect(url, headers: {'origin': 'https://evil.example'}),
        throwsA(isA<WebSocketException>()),
      );
      final own = await WebSocket.connect(
        url,
        headers: {'origin': 'http://127.0.0.1:${server.port}'},
      );
      await own.close();
    });

    test('survives malformed frames', () async {
      final url = base.replace(scheme: 'ws', path: 'db').toString();
      for (final frame in ['not json', '{}', '[0,1,[99]]', <int>[1, 2]]) {
        final socket = await WebSocket.connect(url);
        socket.add(frame);
        await Future<void>.delayed(const Duration(milliseconds: 50));
        await socket.close();
      }
      expect((await http.get(base.resolve('healthz'))).statusCode, 200);
    });
  });
}

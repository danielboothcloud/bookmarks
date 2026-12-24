import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';
import 'package:shelf_web_socket/shelf_web_socket.dart';
import 'package:web_socket_channel/web_socket_channel.dart';

import '../core/remote_channel.dart';
import '../features/bookmarks/data/metadata_fetch_service.dart';
import 'font_proxy.dart';
import 'hosted_library.dart';
import 'request_guard.dart';

const _maxSearchResults = 100;

/// Routes for the hosted app. [site] serves the compiled web client.
Handler buildServerApp({
  required HostedLibrary library,
  required MetadataFetchService metadata,
  required Handler site,
  required http.Client fontClient,
}) {
  final socket = webSocketHandler(
    (WebSocketChannel channel, String? _) => _serveSocket(library, channel),
    // Keeps idle sockets alive through proxies, which often stop at 60 s.
    pingInterval: const Duration(seconds: 30),
  );

  Future<Response> route(Request request) async {
    final query = request.url.queryParameters;
    switch (request.url.path) {
      case 'healthz':
        return Response.ok('ok');
      case 'db':
        return socket(request);
      case 'api/bookmarks' when request.method == 'GET':
        final limit = int.tryParse(query['limit'] ?? '') ?? 30;
        final bookmarks = await library.search(
          query['q'] ?? '',
          limit: limit.clamp(1, _maxSearchResults),
        );
        return _json({'bookmarks': bookmarks});
      case 'api/metadata' when request.method == 'GET':
        final result = await metadata.fetch(query['url'] ?? '');
        return _json({
          'title': result.title,
          'faviconBase64': result.faviconBase64,
        });
      default:
        final response = await site(request);
        final missingFont = response.statusCode == 404 &&
            request.url.path.startsWith('fonts/');
        return missingFont ? proxyFont(fontClient, request) : response;
    }
  }

  return const Pipeline().addMiddleware(rejectCrossSite()).addHandler(route);
}

Response _json(Object body) => Response.ok(
      jsonEncode(body),
      headers: {
        'content-type': 'application/json; charset=utf-8',
        'cache-control': 'no-store',
      },
    );

/// A malformed frame throws inside Drift's stream listener. The zone turns
/// that into a dropped client rather than a crashed server.
void _serveSocket(HostedLibrary library, WebSocketChannel channel) {
  runZonedGuarded(
    () => library.serve(driftJsonChannel(channel)),
    (error, _) {
      stderr.writeln('Database client dropped: $error');
      unawaited(channel.sink.close());
    },
  );
}

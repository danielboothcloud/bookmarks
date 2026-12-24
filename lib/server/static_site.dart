import 'dart:io';

import 'package:crypto/crypto.dart';
import 'package:path/path.dart' as p;
import 'package:shelf/shelf.dart';
import 'package:shelf_static/shelf_static.dart';

/// Serves the compiled web app with content-hash ETags.
///
/// Flutter does not hash file names, and image builds can reuse timestamps,
/// so `Last-Modified` could keep an old client after an upgrade.
Future<Handler> staticSite(Directory root) async {
  final etags = <String, String>{};
  await for (final entity in root.list(recursive: true)) {
    if (entity is! File) continue;
    final path = p.posix.joinAll(p.split(p.relative(entity.path, from: root.path)));
    etags[path] = '"${sha256.convert(await entity.readAsBytes())}"';
  }

  final files = createStaticHandler(root.path, defaultDocument: 'index.html');
  return (Request request) async {
    final path = request.url.path.isEmpty ? 'index.html' : request.url.path;
    final etag = etags[path];
    if (etag == null) return Response.notFound('Not found');

    final headers = {'etag': etag, 'cache-control': 'no-cache'};
    if (request.headers['if-none-match'] == etag) {
      return Response.notModified(headers: headers);
    }
    final response =
        await files(request.change(headers: {'if-modified-since': null}));
    return response.change(headers: {...headers, 'last-modified': null});
  };
}

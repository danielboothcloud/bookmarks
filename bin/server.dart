import 'dart:async';
import 'dart:io';

import 'package:bookmarks/features/bookmarks/data/metadata_fetch_service.dart';
import 'package:bookmarks/server/hosted_library.dart';
import 'package:bookmarks/server/server_app.dart';
import 'package:bookmarks/server/static_site.dart';
import 'package:http/http.dart' as http;
import 'package:path/path.dart' as p;
import 'package:shelf/shelf_io.dart' as shelf_io;

Future<void> main() async {
  final env = Platform.environment;
  final port = int.parse(env['PORT'] ?? '8080');
  final dataDir = env['BOOKMARKS_DATA_DIR'] ?? 'data';
  final webDir = env['BOOKMARKS_WEB_DIR'] ?? p.join('build', 'web');

  final library =
      await HostedLibrary.open(File(p.join(dataDir, 'bookmarks.sqlite')));
  final client = http.Client();
  final metadata = MetadataFetchService(client: client);
  final server = await shelf_io.serve(
    buildServerApp(
      library: library,
      metadata: metadata,
      fontClient: client,
      site: await staticSite(Directory(webDir)),
    ),
    InternetAddress.anyIPv4,
    port,
  );
  stdout.writeln('Bookmarks is listening on port ${server.port}');

  await Future.any([
    ProcessSignal.sigint.watch().first,
    ProcessSignal.sigterm.watch().first,
  ]);
  await server.close(force: true);
  await library.close();
  client.close();
  exit(0);
}

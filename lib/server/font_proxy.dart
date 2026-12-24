import 'package:http/http.dart' as http;
import 'package:shelf/shelf.dart';

final _fontPath = RegExp(r'^fonts/([a-z0-9]+/v\d+/[\w-]+(?:\.[\w-]+)*\.(?:woff2|ttf|otf))$');

/// Fetches Flutter's fallback fonts (emoji, CJK, and so on) from Google.
///
/// The image contains only the default font, because the full set is very
/// large. Going through the server keeps users' browsers off Google.
Future<Response> proxyFont(http.Client client, Request request) async {
  final font = _fontPath.firstMatch(request.url.path)?.group(1);
  if (font == null) return Response.notFound('Not found');
  try {
    final upstream = await client
        .get(Uri.https('fonts.gstatic.com', '/s/$font'))
        .timeout(const Duration(seconds: 15));
    if (upstream.statusCode != 200) return Response.notFound('Not found');
    return Response.ok(
      upstream.bodyBytes,
      headers: {
        'content-type': upstream.headers['content-type'] ?? 'font/woff2',
        // The version is part of the path.
        'cache-control': 'public, max-age=31536000, immutable',
      },
    );
  } catch (_) {
    return Response(502, body: 'Font is not available');
  }
}

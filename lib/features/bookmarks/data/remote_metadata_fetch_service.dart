import 'dart:convert';

import 'package:http/http.dart' as http;

import '../domain/url_metadata.dart';
import 'metadata_fetch_service.dart';

/// Asks the server for page metadata, because CORS stops a browser from
/// reading other sites. Keeps the never-throws contract of the original.
class RemoteMetadataFetchService implements MetadataFetchService {
  RemoteMetadataFetchService(this._endpoint, {http.Client? client})
      : _client = client ?? http.Client();

  final Uri _endpoint;
  final http.Client _client;

  @override
  Future<UrlMetadata> fetch(String url) async {
    try {
      final response = await _client
          .get(_endpoint.replace(queryParameters: {'url': url}));
      if (response.statusCode != 200) return const UrlMetadata();
      final body =
          jsonDecode(utf8.decode(response.bodyBytes)) as Map<String, Object?>;
      return UrlMetadata(
        title: body['title'] as String?,
        faviconBase64: body['faviconBase64'] as String?,
      );
    } catch (_) {
      return const UrlMetadata();
    }
  }

  @override
  void close() => _client.close();
}

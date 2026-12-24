import 'package:shelf/shelf.dart';

/// Rejects requests that another website makes through the user's browser.
///
/// There is no login, and CORS does not cover WebSockets, so any page the
/// user visits could otherwise read and edit the library.
Middleware rejectCrossSite() => (inner) => (request) =>
    isCrossSite(request.headers) ? Response.forbidden('Cross-site') : inner(request);

/// Browsers send `Sec-Fetch-Site` on HTTPS and localhost. Plain HTTP falls
/// back to `Origin`. Non-browser clients send neither and are allowed.
bool isCrossSite(Map<String, String> headers) {
  final site = headers['sec-fetch-site'];
  if (site != null) return site != 'same-origin' && site != 'none';

  final origin = headers['origin'];
  if (origin == null) return false;
  final originHost = Uri.tryParse(origin)?.authority;
  return originHost != headers['host'] &&
      originHost != headers['x-forwarded-host'];
}

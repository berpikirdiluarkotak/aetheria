import 'package:flutter/foundation.dart';

/// Rewrites external HTTPS URLs through the local same-origin proxy when running on Flutter Web localhost.
String resolveWebSafeUrl(String rawUrl) {
  if (!kIsWeb || rawUrl.isEmpty) return rawUrl;
  final base = Uri.base;
  final isLocal = base.host == 'localhost' ||
      base.host == '127.0.0.1' ||
      base.host == '[::1]';
  if (!isLocal) return rawUrl;
  if (rawUrl.startsWith(base.origin) || rawUrl.startsWith('/')) {
    return rawUrl;
  }
  if (rawUrl.startsWith('http://') || rawUrl.startsWith('https://')) {
    return '${base.origin}/proxy?url=${Uri.encodeComponent(rawUrl)}';
  }
  return rawUrl;
}

/// Builds a full URL with query parameters first, then wraps via [resolveWebSafeUrl] on Web.
String buildWebSafeUrl(String baseUrl, [Map<String, String>? queryParameters]) {
  final uri = Uri.parse(baseUrl);
  final full = queryParameters == null || queryParameters.isEmpty
      ? uri.toString()
      : uri.replace(queryParameters: queryParameters).toString();
  return resolveWebSafeUrl(full);
}

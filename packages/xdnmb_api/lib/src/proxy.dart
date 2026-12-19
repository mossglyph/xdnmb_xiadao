/// Reverse proxy & CORS bridge configuration for Web (H5) and custom gateways.
class XdnmbProxy {
  static const String cookieRequestHeader = 'x-proxy-cookie';
  static const String userAgentRequestHeader = 'x-proxy-user-agent';
  static const String setCookieResponseHeader = 'x-proxy-set-cookie';
  static const String locationResponseHeader = 'x-proxy-location';
  static const String targetQueryParam = 'url';
  static const String noRedirectQueryParam = 'no_redirect';

  /// Whether running in a browser environment where `Cookie` / `User-Agent`
  /// request headers are forbidden by Fetch/XHR.
  static bool isWeb = false;

  /// Optional reverse-proxy endpoint, e.g. `http://127.0.0.1:8787` or
  /// `https://proxy.example.com/proxy` or `/proxy`.
  static String? _proxyUrl;

  /// Whether image CDN URLs should also be routed through [_proxyUrl].
  static bool proxyImages = true;

  static String? get proxyUrl => _proxyUrl;

  static set proxyUrl(String? value) {
    final trimmed = value?.trim();
    _proxyUrl = (trimmed != null && trimmed.isNotEmpty) ? trimmed : null;
  }

  static bool get isEnabled => _proxyUrl != null && _proxyUrl!.isNotEmpty;

  static Uri? get _resolvedProxyUri {
    if (!isEnabled) return null;
    final raw = _proxyUrl!;
    final parsed = Uri.tryParse(raw);
    if (parsed == null) return null;
    if (parsed.hasScheme) return parsed;
    if (isWeb) {
      return Uri.base.resolveUri(parsed);
    }
    return Uri.tryParse('http://$raw');
  }

  /// Wraps [target] through the configured reverse proxy if enabled.
  static Uri wrapUri(Uri target, {bool noRedirect = false}) {
    final proxy = _resolvedProxyUri;
    if (proxy == null) return target;

    // Avoid double-wrapping if already pointing to proxy with `url=` param.
    if (target.host == proxy.host &&
        target.port == proxy.port &&
        target.path == proxy.path &&
        target.queryParameters.containsKey(targetQueryParam)) {
      return target;
    }

    final mergedQuery = <String, String>{
      ...proxy.queryParameters,
      targetQueryParam: target.toString(),
      if (noRedirect) noRedirectQueryParam: '1',
    };
    return proxy.replace(
      path: proxy.path.isEmpty ? '/' : proxy.path,
      queryParameters: mergedQuery,
    );
  }

  /// Extracts the original target [Uri] if [uri] was wrapped by [wrapUri].
  static Uri unwrapUri(Uri uri) {
    final target = uri.queryParameters[targetQueryParam];
    if (target != null && target.isNotEmpty) {
      return Uri.tryParse(target) ?? uri;
    }
    return uri;
  }

  /// Wraps an image CDN URL when [isEnabled] and [proxyImages] are true.
  static String wrapImageUrl(String url) {
    if (!isEnabled || !proxyImages || url.isEmpty) return url;
    final parsed = Uri.tryParse(url);
    if (parsed == null) return url;
    return wrapUri(parsed).toString();
  }
}

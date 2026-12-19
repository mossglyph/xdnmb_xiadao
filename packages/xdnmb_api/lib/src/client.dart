import 'dart:convert';

import 'package:http/http.dart' as http;
import 'package:http_parser/http_parser.dart';

import 'http_cookie.dart';
import 'proxy.dart';
import 'urls.dart';

/// 将 cookie 列表转化为 cookie 值
String _toCookies(Iterable<String> cookies) => cookies.join('; ');

/// [http.Response] 的扩展
extension ResponseExtension on http.Response {
  /// 返回 utf8 编码的 [body]，不用 [body] 是因为 X 岛返回的 header 可能不包含编码信息，
  /// 这样解码会出错
  String get utf8Body => utf8.decode(bodyBytes);
}

/// HTTP 状态异常
class HttpStatusException implements Exception {
  /// 状态码
  final int statusCode;

  /// 构造 [HttpStatusException]
  const HttpStatusException(this.statusCode);

  @override
  String toString() =>
      "HttpStatusException: the HTTP response's status code is $statusCode";

  @override
  bool operator ==(Object other) =>
      identical(this, other) ||
      (other is HttpStatusException && statusCode == other.statusCode);

  @override
  int get hashCode => statusCode.hashCode;
}

/// multipart 的实现
class Multipart extends http.MultipartRequest {
  /// 构造 [Multipart]
  ///
  /// [url] 为请求链接
  Multipart(Uri url) : super('POST', url);

  /// 添加字段，值为 [value] 的字符串表达
  void add(String field, Object value) => fields[field] = value.toString();

  /// 添加字段
  void addBytes(String field, List<int> value,
          {String? filename, String? contentType}) =>
      files.add(
        http.MultipartFile.fromBytes(
          field,
          value,
          filename: filename,
          contentType:
              contentType != null ? MediaType.parse(contentType) : null,
        ),
      );
}

/// HTTP client 的实现（同时支持 Native 与 Web / 反代）
class Client extends http.BaseClient {
  /// 默认连接超时时长
  static const Duration defaultConnectionTimeout = Duration(seconds: 15);

  /// 默认`User-Agent`
  static const String _defaultUserAgent = 'xdnmb';

  final http.Client _inner;

  Duration connectionTimeout;

  final String userAgent;

  /// X 岛的 PHP session ID
  String? xdnmbPhpSessionId;

  /// X 岛备用 API 的 PHP session ID
  String? _xdnmbBackupApiPhpSessionId;

  Client({
    http.Client? client,
    Duration? connectionTimeout,
    Duration? idleTimeout,
    String? userAgent,
  })  : _inner = client ?? http.Client(),
        connectionTimeout = connectionTimeout ?? defaultConnectionTimeout,
        userAgent = userAgent ?? _defaultUserAgent;

  /// [xdnmbPhpSessionId] 有效
  bool _xdnmbPhpSessionIdIsValid(Uri url) =>
      xdnmbPhpSessionId != null && XdnmbUrls().isBaseUrl(url);

  /// [_xdnmbBackupApiPhpSessionId] 有效
  bool _xdnmbBackupApiPhpSessionIdIsValid(Uri url) =>
      _xdnmbBackupApiPhpSessionId != null && XdnmbUrls().isBackupApiUrl(url);

  String? _buildCookieValue(Uri url, String? cookie) {
    final target = XdnmbProxy.unwrapUri(url);
    if (cookie == null &&
        !_xdnmbPhpSessionIdIsValid(target) &&
        !_xdnmbBackupApiPhpSessionIdIsValid(target)) {
      return null;
    }
    return _toCookies([
      if (cookie != null) cookie,
      if (_xdnmbPhpSessionIdIsValid(target)) xdnmbPhpSessionId!,
      if (_xdnmbBackupApiPhpSessionIdIsValid(target))
        _xdnmbBackupApiPhpSessionId!,
    ]);
  }

  /// 返回 cookie 头
  Map<String, String>? _cookieHeaders(Uri url, String? cookie) {
    final value = _buildCookieValue(url, cookie);
    if (value == null) return null;
    if (XdnmbProxy.isWeb) {
      return {XdnmbProxy.cookieRequestHeader: value};
    }
    return {
      'cookie': value,
      if (XdnmbProxy.isEnabled) XdnmbProxy.cookieRequestHeader: value,
    };
  }

  /// GET 请求
  Future<http.Response> xGet(Uri url, [String? cookie]) async {
    final response =
        await get(XdnmbProxy.wrapUri(url), headers: _cookieHeaders(url, cookie));
    _checkStatusCode(response);

    return response;
  }

  /// POST form 请求
  Future<http.Response> xPostForm(Uri url, Map<String, String>? form,
      [String? cookie]) async {
    final response = await post(
      XdnmbProxy.wrapUri(url),
      headers: _cookieHeaders(url, cookie),
      body: form,
    );
    _checkStatusCode(response);

    return response;
  }

  /// POST multipart 请求
  Future<http.Response> xPostMultipart(Multipart multipart,
      [String? cookie]) async {
    final originalUrl = multipart.url;
    final wrappedUrl = XdnmbProxy.wrapUri(originalUrl);
    final Multipart targetMultipart;
    if (wrappedUrl != originalUrl) {
      targetMultipart = Multipart(wrappedUrl)
        ..fields.addAll(multipart.fields)
        ..files.addAll(multipart.files)
        ..headers.addAll(multipart.headers);
    } else {
      targetMultipart = multipart;
    }

    final cookieHeaders = _cookieHeaders(originalUrl, cookie);
    if (cookieHeaders != null) {
      targetMultipart.headers.addAll(cookieHeaders);
    }

    final streamedResponse = await send(targetMultipart);
    final response = await http.Response.fromStream(streamedResponse);
    _checkStatusCode(response);

    return response;
  }

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) async {
    if (!XdnmbProxy.isWeb) {
      request.headers.putIfAbsent('user-agent', () => userAgent);
    } else if (XdnmbProxy.isEnabled) {
      request.headers.putIfAbsent(
          XdnmbProxy.userAgentRequestHeader, () => userAgent);
    }

    final response = await _inner.send(request).timeout(connectionTimeout);

    // 获取 xdnmbPhpSessionId 和 _xdnmbBackupApiPhpSessionId
    final setCookie = response.headers[XdnmbProxy.setCookieResponseHeader] ??
        response.headers['set-cookie'];
    if (setCookie != null) {
      final parsedCookies = HttpCookie.parseSetCookieHeader(setCookie);
      final targetUrl = XdnmbProxy.unwrapUri(request.url);
      final urls = XdnmbUrls();
      for (final cookie in parsedCookies) {
        if (cookie.name == 'PHPSESSID') {
          if (urls.isBaseUrl(targetUrl)) {
            xdnmbPhpSessionId = cookie.toCookie;
          } else if (urls.isBackupApiUrl(targetUrl)) {
            _xdnmbBackupApiPhpSessionId = cookie.toCookie;
          }
        }
      }
    }

    return response;
  }

  @override
  void close() {
    _inner.close();
  }
}

/// 检查 HTTP 状态码
void _checkStatusCode(http.Response response) {
  if (response.statusCode != 200) {
    throw HttpStatusException(response.statusCode);
  }
}

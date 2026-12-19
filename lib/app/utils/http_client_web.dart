import 'package:flutter/material.dart';
import 'package:http/http.dart' as http;
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

/// Web 端由浏览器管理根证书，无需手动注入
Future<void> addPlatformCerts() async {}

class XdnmbHttpClient extends http.BaseClient {
  static const Duration idleTimeout = Duration(seconds: 90);

  static String userAgent = 'xdnmb-web';

  static final http.Client _inner = http.Client();

  static http.Client get httpClient => _client;

  static final XdnmbHttpClient _client = XdnmbHttpClient._internal();

  static void updateConnectionTimeout(Duration timeout) {}

  static Future<void> setUserAgent() async {
    XdnmbProxy.isWeb = true;
    try {
      final version = (await PackageInfo.fromPlatform()).version;
      XdnmbHttpClient.userAgent = 'xdnmb-$version';
    } catch (_) {
      XdnmbHttpClient.userAgent = 'xdnmb-web';
    }
  }

  factory XdnmbHttpClient() => _client;

  XdnmbHttpClient._internal();

  @override
  Future<http.StreamedResponse> send(http.BaseRequest request) {
    debugPrint('send a Web HTTP request, url: ${request.url}');
    return _inner.send(request);
  }
}

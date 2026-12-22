import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:http/http.dart' as http;
import 'package:http/io_client.dart';
import 'package:package_info_plus/package_info_plus.dart';
import 'package:xdnmb_api/xdnmb_api.dart';

import '../data/services/settings.dart';

/// 添加 Let’s Encrypt 的证书
Future<void> addPlatformCerts() async {
  try {
    final x1 = await PlatformAssetBundle().load('assets/ca/isrgrootx1.pem');
    SecurityContext.defaultContext
        .setTrustedCertificatesBytes(x1.buffer.asInt8List());
    final x2 = await PlatformAssetBundle().load('assets/ca/isrg-root-x2.pem');
    SecurityContext.defaultContext
        .setTrustedCertificatesBytes(x2.buffer.asInt8List());
  } catch (e) {
    debugPrint('加载根证书跳过或已存在：$e');
  }
}

class XdnmbHttpClient extends IOClient {
  static const Duration idleTimeout = Duration(seconds: 90);

  static String userAgent = 'xdnmb';

  static HttpClient? _rawHttpClientInstance;

  static HttpClient get _rawHttpClient =>
      _rawHttpClientInstance ??= HttpClient()
        ..connectionTimeout = SettingsService.connectionTimeoutSecond
        ..idleTimeout = idleTimeout
        ..findProxy = HttpClient.findProxyFromEnvironment
        ..userAgent = userAgent
        ..connectionFactory = (url, proxyHost, proxyPort) {
          late final Future<ConnectionTask<Socket>> connection;
          if (url.isScheme('https') && proxyHost == null && proxyPort == null) {
            final port = url.hasPort ? url.port : HttpClient.defaultHttpsPort;
            connection = SecureSocket.startConnect(url.host, port);
          } else {
            if (proxyHost != null && proxyPort != null) {
              connection = Socket.startConnect(proxyHost, proxyPort);
            } else {
              final port = url.hasPort ? url.port : HttpClient.defaultHttpPort;
              connection = Socket.startConnect(url.host, port);
            }
          }

          connection.then(
            (task) => task.socket.timeout(
                SettingsService.connectionTimeoutSecond, onTimeout: () {
              task.cancel();

              throw const SocketException('Connection timed out');
            }),
          );

          return connection;
        };

  static http.Client get httpClient => _client;

  static final XdnmbHttpClient _client = XdnmbHttpClient._internal();

  static void updateConnectionTimeout(Duration timeout) {
    _rawHttpClientInstance?.connectionTimeout = timeout;
  }

  static Future<void> setUserAgent() async {
    XdnmbProxy.isWeb = false;
    final version = (await PackageInfo.fromPlatform()).version;
    XdnmbHttpClient.userAgent = 'xdnmb-$version';
    _rawHttpClientInstance?.userAgent = XdnmbHttpClient.userAgent;
  }

  factory XdnmbHttpClient() => _client;

  XdnmbHttpClient._internal() : super(_rawHttpClient);

  @override
  Future<IOStreamedResponse> send(http.BaseRequest request) {
    debugPrint('send an HTTP request, url: ${request.url}');

    return super.send(request);
  }
}

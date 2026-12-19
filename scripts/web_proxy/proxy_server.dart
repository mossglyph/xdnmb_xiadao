// 霞岛EX Web (H5) 轻量反向代理与静态托管服务
// 启动方式：
//   dart run scripts/web_proxy/proxy_server.dart --port=8787
// 功能：
//   1. 提供 /proxy?url=<encoded_url> 跨域代理，自动完成 CORS 头与 Cookie 转发
//      （浏览器禁止直接发送 Cookie 请求头及读取跨域 Set-Cookie）
//   2. 若存在 build/web 目录，自动在同一端口托管 H5 静态资源

import 'dart:async';
import 'dart:io';

const List<String> _allowedHostSuffixes = [
  'nmbxd.com',
  'nmbxd1.com',
  'nmb.best',
  'ovear.info',
];

bool _isAllowedHost(String host) {
  final lower = host.toLowerCase();
  for (final suffix in _allowedHostSuffixes) {
    if (lower == suffix || lower.endsWith('.$suffix')) {
      return true;
    }
  }
  return false;
}

void _addCorsHeaders(HttpResponse response, HttpRequest request) {
  final origin = request.headers.value('origin') ?? '*';
  response.headers
    ..set('Access-Control-Allow-Origin', origin)
    ..set('Access-Control-Allow-Methods', 'GET, POST, OPTIONS')
    ..set(
      'Access-Control-Allow-Headers',
      request.headers.value('access-control-request-headers') ??
          'Content-Type, X-Proxy-Cookie, X-Proxy-User-Agent',
    )
    ..set(
      'Access-Control-Expose-Headers',
      'X-Proxy-Set-Cookie, X-Proxy-Location, Content-Type, Content-Length',
    )
    ..set('Access-Control-Max-Age', '86400');
}

String _contentTypeForPath(String path) {
  final lower = path.toLowerCase();
  if (lower.endsWith('.html')) return 'text/html; charset=utf-8';
  if (lower.endsWith('.js') || lower.endsWith('.mjs')) {
    return 'application/javascript; charset=utf-8';
  }
  if (lower.endsWith('.wasm')) return 'application/wasm';
  if (lower.endsWith('.json')) return 'application/json; charset=utf-8';
  if (lower.endsWith('.css')) return 'text/css; charset=utf-8';
  if (lower.endsWith('.png')) return 'image/png';
  if (lower.endsWith('.jpg') || lower.endsWith('.jpeg')) return 'image/jpeg';
  if (lower.endsWith('.gif')) return 'image/gif';
  if (lower.endsWith('.svg')) return 'image/svg+xml';
  if (lower.endsWith('.ttf')) return 'font/ttf';
  if (lower.endsWith('.otf')) return 'font/otf';
  if (lower.endsWith('.woff2')) return 'font/woff2';
  return 'application/octet-stream';
}

Future<void> _handleProxy(HttpRequest request, HttpClient upstream) async {
  _addCorsHeaders(request.response, request);

  if (request.method == 'OPTIONS') {
    request.response.statusCode = HttpStatus.noContent;
    await request.response.close();
    return;
  }

  final targetRaw = request.uri.queryParameters['url'];
  if (targetRaw == null || targetRaw.isEmpty) {
    request.response
      ..statusCode = HttpStatus.badRequest
      ..write('Missing query parameter: url');
    await request.response.close();
    return;
  }

  final targetUri = Uri.tryParse(targetRaw);
  if (targetUri == null ||
      !(targetUri.isScheme('http') || targetUri.isScheme('https')) ||
      !_isAllowedHost(targetUri.host)) {
    request.response
      ..statusCode = HttpStatus.forbidden
      ..write('Target host is not in allowlist: $targetRaw');
    await request.response.close();
    return;
  }

  final noRedirect = request.uri.queryParameters['no_redirect'] == '1';

  try {
    final upstreamReq = await upstream.openUrl(request.method, targetUri);
    upstreamReq.followRedirects = !noRedirect;

    final proxyCookie = request.headers.value('x-proxy-cookie');
    if (proxyCookie != null && proxyCookie.isNotEmpty) {
      upstreamReq.headers.set(HttpHeaders.cookieHeader, proxyCookie);
    }

    final proxyUa = request.headers.value('x-proxy-user-agent');
    upstreamReq.headers.set(
      HttpHeaders.userAgentHeader,
      (proxyUa != null && proxyUa.isNotEmpty) ? proxyUa : 'xdnmb-web-proxy',
    );

    final contentType = request.headers.value(HttpHeaders.contentTypeHeader);
    if (contentType != null) {
      upstreamReq.headers.set(HttpHeaders.contentTypeHeader, contentType);
    }

    await request.cast<List<int>>().pipe(upstreamReq);
    final upstreamRes = await upstreamReq.close();

    final setCookies = upstreamRes.headers[HttpHeaders.setCookieHeader];
    if (setCookies != null && setCookies.isNotEmpty) {
      request.response.headers
          .set('X-Proxy-Set-Cookie', setCookies.join(', '));
    }

    final location = upstreamRes.headers.value(HttpHeaders.locationHeader);
    if (location != null && location.isNotEmpty) {
      request.response.headers.set('X-Proxy-Location', location);
    }

    final resContentType =
        upstreamRes.headers.value(HttpHeaders.contentTypeHeader);
    if (resContentType != null) {
      request.response.headers
          .set(HttpHeaders.contentTypeHeader, resContentType);
    }

    // In no_redirect mode, return 200 so browser Fetch exposes headers cleanly.
    request.response.statusCode =
        (noRedirect && upstreamRes.isRedirect) ? 200 : upstreamRes.statusCode;
    await upstreamRes.pipe(request.response);
  } catch (e) {
    request.response
      ..statusCode = HttpStatus.badGateway
      ..write('Upstream request failed: $e');
    await request.response.close();
  }
}

Future<void> _handleStatic(HttpRequest request, Directory webDir) async {
  var relPath = request.uri.path;
  if (relPath.isEmpty || relPath == '/') {
    relPath = '/index.html';
  }
  final cleanRel = relPath.startsWith('/') ? relPath.substring(1) : relPath;
  var file = File('${webDir.path}${Platform.pathSeparator}$cleanRel');
  if (!await file.exists()) {
    // SPA fallback
    file = File('${webDir.path}${Platform.pathSeparator}index.html');
  }
  if (!await file.exists()) {
    request.response
      ..statusCode = HttpStatus.notFound
      ..write(
          'Web build not found at ${webDir.path}. Run `flutter build web` first, or pass `?url=...` to `/proxy`.');
    await request.response.close();
    return;
  }

  request.response.headers
      .set(HttpHeaders.contentTypeHeader, _contentTypeForPath(file.path));
  request.response.headers.set(HttpHeaders.cacheControlHeader, 'no-cache');
  await file.openRead().pipe(request.response);
}

Future<void> main(List<String> args) async {
  var host = '0.0.0.0';
  var port = 8787;
  var webDirPath = 'build/web';

  for (final arg in args) {
    if (arg.startsWith('--port=')) {
      port = int.tryParse(arg.substring('--port='.length)) ?? port;
    } else if (arg.startsWith('--host=')) {
      host = arg.substring('--host='.length);
    } else if (arg.startsWith('--web-dir=')) {
      webDirPath = arg.substring('--web-dir='.length);
    }
  }

  final upstream = HttpClient()
    ..connectionTimeout = const Duration(seconds: 15)
    ..idleTimeout = const Duration(seconds: 90);
  final webDir = Directory(webDirPath);

  final server = await HttpServer.bind(host, port);
  stdout.writeln('霞岛EX H5 反代服务已启动: http://127.0.0.1:$port');
  stdout.writeln('反代接口地址: http://127.0.0.1:$port/proxy');

  await for (final request in server) {
    if (request.uri.path == '/proxy' ||
        request.uri.queryParameters.containsKey('url')) {
      unawaited(_handleProxy(request, upstream));
    } else {
      unawaited(_handleStatic(request, webDir));
    }
  }
}

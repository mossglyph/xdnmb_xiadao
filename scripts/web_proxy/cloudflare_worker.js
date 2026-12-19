// 霞岛EX H5 Serverless 反向代理脚本（可直接部署至 Cloudflare Workers）
// 部署后在 霞岛EX -> 设置 -> 高级设置 -> 网络设置 -> Web 反向代理地址 中填入 Worker URL 即可。

const ALLOWED_SUFFIXES = [
  'nmbxd.com',
  'nmbxd1.com',
  'nmb.best',
  'ovear.info',
];

function isAllowedHost(hostname) {
  const lower = hostname.toLowerCase();
  return ALLOWED_SUFFIXES.some(
    (suffix) => lower === suffix || lower.endsWith(`.${suffix}`),
  );
}

function corsHeaders(request) {
  const origin = request.headers.get('Origin') || '*';
  const reqHeaders =
    request.headers.get('Access-Control-Request-Headers') ||
    'Content-Type, X-Proxy-Cookie, X-Proxy-User-Agent';
  return {
    'Access-Control-Allow-Origin': origin,
    'Access-Control-Allow-Methods': 'GET, POST, OPTIONS',
    'Access-Control-Allow-Headers': reqHeaders,
    'Access-Control-Expose-Headers':
      'X-Proxy-Set-Cookie, X-Proxy-Location, Content-Type, Content-Length',
    'Access-Control-Max-Age': '86400',
  };
}

export default {
  async fetch(request) {
    if (request.method === 'OPTIONS') {
      return new Response(null, { status: 204, headers: corsHeaders(request) });
    }

    const reqUrl = new URL(request.url);
    const targetRaw = reqUrl.searchParams.get('url');
    if (!targetRaw) {
      return new Response('Missing query parameter: url', {
        status: 400,
        headers: corsHeaders(request),
      });
    }

    let targetUrl;
    try {
      targetUrl = new URL(targetRaw);
    } catch {
      return new Response('Invalid target URL', {
        status: 400,
        headers: corsHeaders(request),
      });
    }

    if (!isAllowedHost(targetUrl.hostname)) {
      return new Response('Forbidden target host', {
        status: 403,
        headers: corsHeaders(request),
      });
    }

    const noRedirect = reqUrl.searchParams.get('no_redirect') === '1';
    const outHeaders = new Headers();
    const contentType = request.headers.get('Content-Type');
    if (contentType) outHeaders.set('Content-Type', contentType);

    const proxyCookie = request.headers.get('X-Proxy-Cookie');
    if (proxyCookie) outHeaders.set('Cookie', proxyCookie);

    const proxyUa = request.headers.get('X-Proxy-User-Agent');
    outHeaders.set('User-Agent', proxyUa || 'xdnmb-web-worker');

    const upstreamRes = await fetch(targetUrl.toString(), {
      method: request.method,
      headers: outHeaders,
      body:
        request.method === 'GET' || request.method === 'HEAD'
          ? undefined
          : request.body,
      redirect: noRedirect ? 'manual' : 'follow',
    });

    const resHeaders = new Headers(corsHeaders(request));
    const resContentType = upstreamRes.headers.get('Content-Type');
    if (resContentType) resHeaders.set('Content-Type', resContentType);

    const setCookie = upstreamRes.headers.get('Set-Cookie');
    if (setCookie) resHeaders.set('X-Proxy-Set-Cookie', setCookie);

    const location = upstreamRes.headers.get('Location');
    if (location) resHeaders.set('X-Proxy-Location', location);

    const status =
      noRedirect && upstreamRes.status >= 300 && upstreamRes.status < 400
        ? 200
        : upstreamRes.status;

    return new Response(upstreamRes.body, { status, headers: resHeaders });
  },
};

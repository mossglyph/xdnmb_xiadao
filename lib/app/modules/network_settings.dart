import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:get/get.dart';

import '../data/services/settings.dart';
import '../data/services/xdnmb_client.dart';
import '../utils/http_client.dart';
import '../widgets/dialog.dart';
import '../widgets/listenable.dart';

class _UseBackupApi extends StatelessWidget {
  const _UseBackupApi();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;
    final client = XdnmbClientService.to.client;

    return ListenBuilder(
      listenable: settings.useBackupApiListenable,
      builder: (context, child) => SwitchListTile(
        // autocorrect: false
        title: const Text('使用X岛备用API'),
        // autocorrect: true
        value: settings.useBackupApi,
        onChanged: (value) {
          client.useBackupApi(value);
          settings.useBackupApi = value;
        },
      ),
    );
  }
}

class _ConnectionTimeout extends StatelessWidget {
  const _ConnectionTimeout();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.connectionTimeoutListenable,
      builder: (context, child) => ListTile(
        title: const Text('建立网络连接的超时时间（秒）'),
        trailing: Text('${settings.connectionTimeout}'),
        onTap: () async {
          final n = await Get.dialog<int>(NumRangeDialog<int>(
              text: '超时秒数', initialValue: settings.connectionTimeout, min: 1));

          if (n != null) {
            settings.connectionTimeout = n;
            XdnmbHttpClient.updateConnectionTimeout(
                SettingsService.connectionTimeoutSecond);
            XdnmbClientService.to.client.connectionTimeout =
                SettingsService.connectionTimeoutSecond;
          }
        },
      ),
    );
  }
}

class _WebProxySettings extends StatelessWidget {
  const _WebProxySettings();

  @override
  Widget build(BuildContext context) {
    final settings = SettingsService.to;

    return ListenBuilder(
      listenable: settings.webProxyListenable,
      builder: (context, child) {
        final proxyUrl = settings.webProxyUrl;
        final hasProxy = proxyUrl.isNotEmpty;

        return Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            const Divider(height: 10.0, thickness: 1.0),
            ListTile(
              title: const Text('反向代理网关地址（H5 跨域 / Cookie 转发）'),
              subtitle: Text(
                hasProxy
                    ? proxyUrl
                    : (kIsWeb
                        ? '未配置（浏览器受 CORS 与禁止发送 Cookie 请求头限制，需配置反代）'
                        : '未开启（原生端默认直连，也可配置自定义反代）'),
              ),
              trailing: const Icon(Icons.edit_outlined),
              onTap: () async {
                final textController = TextEditingController(text: proxyUrl);
                final result = await Get.dialog<String>(
                  AlertDialog(
                    title: const Text('反向代理网关地址'),
                    content: ConstrainedBox(
                      constraints: const BoxConstraints(maxWidth: 460.0),
                      child: Column(
                        mainAxisSize: MainAxisSize.min,
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          TextField(
                            controller: textController,
                            autofocus: true,
                            decoration: const InputDecoration(
                              hintText: '例如 http://127.0.0.1:8787/proxy 或 /proxy',
                              helperText: '留空则停用反向代理',
                            ),
                            onSubmitted: (v) => Get.back<String>(result: v),
                          ),
                          const SizedBox(height: 8.0),
                          Text(
                            '本地启动反代：dart run scripts/web_proxy/proxy_server.dart\n'
                            '线上部署：可使用 scripts/web_proxy/cloudflare_worker.js',
                            style: Theme.of(context).textTheme.bodySmall,
                          ),
                        ],
                      ),
                    ),
                    actions: [
                      if (kIsWeb)
                        TextButton(
                          onPressed: () {
                            textController.text =
                                SettingsService.defaultWebProxyUrl;
                          },
                          child: const Text('恢复默认'),
                        ),
                      TextButton(
                        onPressed: () => Get.back<String>(),
                        child: const Text('取消'),
                      ),
                      TextButton(
                        onPressed: () =>
                            Get.back<String>(result: textController.text),
                        child: const Text('确定'),
                      ),
                    ],
                  ),
                );

                if (result != null) {
                  settings.webProxyUrl = result;
                  await XdnmbClientService.to.reloadNetwork();
                }
              },
            ),
            SwitchListTile(
              title: const Text('通过反向代理加载图片'),
              subtitle: const Text('启用反代时一并代理 CDN 图片，避免浏览器跨域限制'),
              value: settings.proxyImages,
              onChanged: hasProxy ? (v) => settings.proxyImages = v : null,
            ),
          ],
        );
      },
    );
  }
}

class NetworkSettingsView extends StatelessWidget {
  const NetworkSettingsView({super.key});

  @override
  Widget build(BuildContext context) => Scaffold(
        appBar: AppBar(
          title: const Text('网络设置'),
        ),
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 760.0),
            child: ListView(
              children: const [
                _UseBackupApi(),
                _ConnectionTimeout(),
                _WebProxySettings(),
              ],
            ),
          ),
        ),
      );
}

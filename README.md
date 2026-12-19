# 霞岛EX

An alternative fork from [霞岛](https://github.com/orzogc/xdnmb), adapted across Android phones & tablets, H5 (Flutter Web), and PC desktop (Windows / macOS / Linux).

# Features & Differences

* [x] **安卓平板、H5 网页端与电脑桌面端全平台适配**：
  * 宽屏常驻可折叠左侧导航栏与浏览器风格顶部多标签栏（支持鼠标中键关闭、右键菜单管理）。
  * 同时支持 **「主从分栏（左列表 + 右串详情，可拖拽调节宽度）」** 与 **「多列瀑布流 + 居中阅读」** 两种宽屏模式，可在顶栏一键切换或在「设置 -> 界面设置 -> 界面基本设置」中配置。
  * 桌面与键鼠深度优化：宽屏发串悬浮弹窗、二级页面与对话框居中限宽、串卡片/版块右键菜单、看图鼠标滚轮焦点缩放、快捷键（`Esc` 返回/关闭、`F5` 刷新、发串 `Ctrl/Cmd + Enter` 发送、看图 `+/-` 缩放、`R` 旋转、`Ctrl/Cmd + S` 保存）。
  * 完整支持 **Flutter Web (H5)** 编译运行（IndexedDB 本地持久化 + 可配置跨域反向代理网关）。
* [x] Move **Spoiler** and **Full Width Space** to menu bar when editing the post.
* [ ] Known bug from Flutter: When adding full-width space to the end of the text, cursor fails to move to the right
  place. [#149099](https://github.com/flutter/flutter/issues/149099)

# H5 (Flutter Web) 构建与反向代理说明

浏览器环境受 CORS 跨域策略及禁止自定义 `Cookie` 请求头限制，H5 端需配合轻量反向代理转发请求：

1. 构建 H5 静态资源：
   ```bash
   flutter build web
   ```
2. 启动内置轻量反代与静态托管服务（同时托管 `build/web` 与 `/proxy` 接口）：
   ```bash
   dart run scripts/web_proxy/proxy_server.dart --port=8787
   ```
   打开 `http://127.0.0.1:8787` 即可直接使用；也可将 `scripts/web_proxy/cloudflare_worker.js` 部署到 Serverless 环境，并在应用内 **设置 -> 高级设置 -> 网络设置 -> 反向代理网关地址** 中填入对应地址。

# Support the Developer

Thanks to [orzogc](https://github.com/orzogc)!

<https://afdian.net/a/orzogc>

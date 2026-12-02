# 拷贝漫画 & 绅士漫画图源卡顿、翻话加载失败及 URL 异常排查与解决记录

> 记录日期：2026-12-02  
> 适用项目：Venera（Flutter 客户端 + JS 漫画源脚本）

---

## 一、问题现象

1. **拷贝漫画（`copy_manga`）**：整体较卡，尤其是**看完一话后，下一话经常长时间转圈甚至难以加载出来**。
2. **绅士漫画（`wnacg`）**：加载缓慢，且**网页 URL / 域名刷新疑似失效**。

---

## 二、全链路排查与实测诊断

Venera 的漫画加载由两层协同完成：
- **客户端网络与图片引擎层**（本仓库 `lib/network/`、`lib/foundation/`、`assets/init.js`）
- **漫画源 JS 脚本层**（上游默认指向 `venera-app/venera-configs` 的 `copy_manga.js` v1.4.3 与 `wnacg.js` v1.0.6）

我们同步对客户端核心代码做了静态审查，并针对两个站点的真实接口/发布页执行了多轮实测抓包诊断，发现了**客户端通用瓶颈**与**两个图源各自的根因**。

### 2.1 Venera 客户端底层性能与稳定性缺陷（同时影响两个图源）

1. **图片命中磁盘缓存后仍会重复走网络下载（高危）**
   - 位置：`lib/network/images.dart` 中 `ImageDownloader.loadThumbnail`（原 L19-26）与 `ImageDownloader._loadComicImage`（原 L129-136）。
   - 根因：当 `cache != null` 时，`yield ImageDownloadProgress(...)` 后**漏写了 `return;`**。由于 `loadComicImage` 使用 `_StreamWrapper` 包装底层流，调用方 `ReaderImageProvider` 在拿到缓存字节 `break` 后并不会终止 `_StreamWrapper._listen()`；预下载 `_preDownloadImage` 更是无监听者。结果就是**哪怕图片早已缓存在本地，每次仍会向服务器重新发起完整 HTTP 下载**，白白浪费带宽并放大触发服务端限流的概率。

2. **每次 HTTP 请求都新建底层 `rhttp` 客户端，完全无法复用 TCP/TLS 连接池（高危）**
   - 位置：`lib/network/app_dio.dart` 中 `RHttpAdapter.fetch()`（原 L230）。
   - 根因：每次请求都调用静态方法 `rhttp.Rhttp.request(..., settings: await settings)`，导致每加载一张漫画图片都要重新创建 Rust `reqwest::Client` 并执行一次完整的 DNS + TCP + TLS 握手（尽管配置了 `keepAliveTimeout: 60s`，却因无共享 `RhttpClient` 实例而彻底失效）。
   - **实测对比（拷贝漫画 CDN 连续下载 6 张 1500x WebP/JPG 图片）**：
     - 每次新建连接（原实现）：**8.28s**（平均 1.38s/张）
     - Keep-Alive 复用连接：**5.85s**（平均 0.97s/张，**提速约 30%**，一话 30~60 页可省去数十次 TLS 握手并显著降低 WAF/CDN 限流与握手重置概率）。

3. **切话时旧章节图片请求未真正取消 + 阅读器图片并发无上限**
   - 位置：`lib/network/app_dio.dart`、`lib/network/images.dart`。
   - 根因：`RHttpAdapter.fetch()` 忽略了 Dio 传入的 `cancelFuture`（未绑定 `rhttp.CancelToken`）；`ImageDownloader.cancelAllLoadingImages()` 也只是标记布尔位，切到下一话时上一话仍在下载的几十个流继续占用连接和限流配额。同时 `_loadComicImage` 不像缩略图 `CachedImageProvider` 那样限制并发数，滑动或预加载时会瞬间打满连接。

4. **`NetworkCacheManager` 中未捕获异常的 `HEAD` 校验可导致请求永久挂起**
   - 位置：`lib/network/cache.dart`（原 L116-132）。
   - 根因：对 5 秒 ~ 2 小时内的 GET 缓存，拦截器会先构造新 `AppDio()` 发一次 `HEAD` 请求做校验，且**没有任何 `try/catch` 和 `validateStatus`**。一旦站点拒绝 `HEAD`（返回 405/403/210/超时），`async onRequest` 抛出未捕获异常且不再调用 `handler.next/reject`，导致请求**永久死锁转圈**；即便成功也白白增加 1 次 RTT。

5. **`assets/init.js` 传参错位 & 大响应全量写日志**
   - `assets/init.js` 中 `Network.get(url, headers, extra)` 和 `Network.delete(url, headers, extra)` 调用 `this.sendRequest(method, url, headers, extra)`，误将第 5 参数 `extra` 传给了第 4 参数 `data`。
   - `MyLogInterceptor.onResponse` 未截断超长 HTML/JSON 响应体，增加内存和日志负担。

---

### 2.2 拷贝漫画源（`copy_manga.js`）根因分析

通过实测 `api.copy-manga.com/api/v3/system/network2`、`appVersion/last`、`api.copy2000.online`、`api.copy202601.com` 以及网页端 `www.manga2026.xyz`，定位到 5 个核心问题：

1. **App API 严格触发 HTTP `210` 风控限流，且原脚本在 `loadEp` 中死等 40 秒×5 次（主因）**
   - 实测在短时间连续调用 App API（`/api/v3/comic2/{id}`、`/chapters`、`/chapter2/{epId}`）时，服务端直接返回：
     ```json
     {
       "code": 210,
       "message": "請到官網更新最新APP(https://www.copy4000.com/download), 您或您身邊的人曾經下載過破解版本的拷貝漫畫，請下載安裝正版之後等待1小時，限制會自動解除。"
     }
     ```
     或短时频率限制 `Expected available in XX seconds`。
   - 原 `copy_manga.js`（v1.4.3）存在三重叠加缺陷：
     - 请求头硬编码旧版本号 `COPY/3.0.6`（实测 `appVersion/last?platform=3` 最新官方安卓版已升级至 **`3.1.1`**，发布于 2026-11-10）；
     - `auto_clear_device_info` 默认为 `false`，导致连续看章节时始终复用同一组设备指纹；
     - `loadEp` 收到任意 `210` 时，不区分 1 小时风控还是短时限流，**盲目 `setTimeout(..., 40000)` 阻塞 40 秒并重试最多 5 次（最长卡死 200 秒）**——这就是“看一话后下一话死活加载不出来”的直接原因！

2. **无网页端免 210 回退通道**
   - 实测发现：即便当前 IP 在 App API 上正处于 `210` 限制状态，拷贝漫画网页端（`www.manga2026.xyz`，可从 `/api/v3/system/config/2000/1` 动态获取）依然完全畅通：
     - `/comic/{id}` 页面包含动态 16 字节 AES-128-CBC 密钥：`<div class="disposablePass" disposable="0p0zzpvv.nmn.oop">`；
     - `/comicdetail/{id}/chapters`（带 `dnts: 1` 头）一次性返回所有分组的完整加密章节列表（无需 100 话分页循环）；
     - `/comic/{id}/chapter/{epId}` 中 `<div class="imageData" contentKey="...">` 使用同密钥 AES-128-CBC 解密即可直接得到完整图片列表；
     - 实测连续加载 **5 话** 耗时仅 **0.50s ~ 1.64s/话**，**0 次 210 限流**。
   - **关键细节**：审查 `lib/foundation/js_engine.dart`（L460-475）发现 Venera 的 `Convert.decryptAesCbc` 使用底层 `CBCBlockCipher(AESEngine())`，**不会自动去除 PKCS7 Padding**，因此在 JS 层必须手动校验并剥离尾部 PKCS7 填充字节后再 `Convert.decodeUtf8`。

3. **`refreshAppApi()` 写错字段导致长期停留在慢速旧 API 域名**
   - 原脚本 L1140 写了 `this.settings.base_url = data.results.api[0][0]`，把配置项对象覆盖成了字符串，而 `this.loadSetting('base_url')` 实际读取的是持久化配置，结果永远不会生效。
   - 实测旧默认域名 `api.copy2000.online` 响应耗时 **3.28s**，而 `network2` 返回的新域名 `api.copy202601.com` 仅需 **1.45s**。

4. **静态属性引用错误 & `getReqID()` 每次请求阻塞**
   - 原脚本 L191、L195 误写 `this.defaultCopyRegion` / `this.defaultImageQuality`（实际为 `static` 属性，实例访问为 `undefined`）。
   - 大陆线路（`region=1`）下每次 `loadInfo`/`fetchSingle`/`loadEp` 都要额外请求 `marketing.aiacgn.com`（每次增加 ~1.0s，超时更达 15s），未做缓存。
   - `sendComment` L909 存在 `error("Login expired")` 未定义函数 Bug，且 `loadInfo` 未返回 `url` 与 `link` 处理器。

---

### 2.3 绅士漫画源（`wnacg.js`）根因分析

通过实测 `https://wn01.link/`、`https://wnacglink.com/`、`https://wnacglink.net/` 及各线路域名，定位到 5 个核心问题：

1. **官方发布页 `wn01.link` 已全面改版，原 `a[href]` 解析彻底失效（URL 问题主因）**
   - 实测访问 `https://wn01.link/`（200 OK，61KB），页面所有 6 个 `<a>` 标签的 `href` 全部变成了 `"#"`！
   - 新的发布页由 Cloudflare Worker 将每周最新可用线路注入到内联脚本 JSON 中：
     ```js
     window.__INITIAL_CONFIG__ = {
       "updatedAt": "2026-11-30",
       "releasePageUrl": "https://wnacglink.com",
       "releaseBackupUrl": "https://wnacglink.net",
       "sites": [
         {"name": "最新線路一", "url": "https://www.wncomics.shop", ...},
         {"name": "最新線路二", "url": "https://www.wngallery.shop", ...},
         {"name": "備用線路三", "url": "https://www.pagewn.shop", ...},
         {"name": "備用線路四", "url": "https://www.wncomic.shop", ...}
       ]
     };
     ```
   - 原 `wnacg.js`（v1.0.6）仅用 `document.querySelectorAll("a[href]")` 抓取域名，结果每次都解析出 **0 个域名**（`Update Failed`），只能回退到慢速/易被阻断的 `wnacg.com`，或直接抛出 `Selected domain is unavailable`。

2. **刷新后的域名未持久化，且默认不启用刷新出的域名**
   - `static domains = []` 仅存内存；App 重启时 `init()` 异步延迟执行，启动瞬间请求就会因 `domains` 为空报错。
   - `domainSelection` 默认为 `"0"`（自定义域名 `wnacg.com`），即使开启了“启动时刷新域名列表”，也从未真正切换到新域名，更没有自动故障转移（Failover）。

3. **封面/图片 URL 拼接存在硬编码截断隐患 & 缺少漫画网页 `url` 与链接解析**
   - 原 `loadInfo` 写死 `cover = 'https:' + cover; cover = cover.substring(0, 6) + cover.substring(8)`，仅对 `////` 开头有效，一旦站点改为 `//` 或 `https://` 就会把 URL 截坏成 `https:t4...`。
   - 原 `loadEp` 用 `//[^"]+/[^"]+\.[^"]+` 后硬截掉最后 1 个字符（假定末尾必有 `\`），且未过滤末尾的收藏提示图 `/themes/weitu/images/bg/shoucang.jpg`。
   - `loadInfo` 未返回 `ComicDetails.url`（导致无法在浏览器打开/复制正确网页链接），也缺少 `comic.link` 域名匹配。

4. **收藏夹 URL 拼写错误 & `HtmlDocument` 内存泄漏**
   - `favorites.loadComics` URL 误写为 `.html.html`（多了一个 `.html`）。
   - `favorites.loadFolders` 从未调用 `document.dispose()`，且多处异常分支未释放 `HtmlDocument`，容易触发 `JsEngine` 的文档池上限警告与内存泄漏。

---

## 三、修复方案与代码改动清单

### 3.1 Venera 客户端修复

| 文件 | 改动说明 |
| --- | --- |
| `lib/network/app_dio.dart` | 1. 将 `RHttpAdapter` 从每次请求新建客户端改为**按网络配置键（Proxy/SNI/证书/DNS）复用的共享 `rhttp.RhttpClient` 连接池**，并支持并发创建防重入与 `RHttpAdapter.resetClient()` 主动失效。<br>2. 将 Dio 的 `cancelFuture` 真正绑定到 `rhttp.CancelToken`，取消请求时立即中止底层 Rust 请求。<br>3. `MyLogInterceptor.onResponse` 对超过 4096 字符的响应体进行截断。 |
| `lib/network/images.dart` | 1. 修复 `loadThumbnail` 与 `_loadComicImage` 缓存命中后漏写 `return;` 导致的重复网络下载。<br>2. 复用共享 `AppDio` 实例并接入真实 `CancelToken`：切换章节调用 `cancelAllLoadingImages()` 时立即中止在途图片下载。<br>3. 新增阅读器图片并发队列限制（最大并发 `6`），避免瞬间打满连接触发图源风控。<br>4. 统一通过 `_normalizeImageUrl` 规范化 `////`、`//` 协议相对 URL，并安全转换 JS 传入的 headers Map。 |
| `lib/network/cache.dart` | 1. 跳过 `ResponseType.stream`（图片流由磁盘 `CacheManager` 独立管理）。<br>2. 将 5s~2h 缓存的 `HEAD` 校验包裹在 `try/catch` 中，设置 `validateStatus: (_) => true` 与 5s 短超时，彻底消除 `HEAD` 失败导致的请求死锁挂起。 |
| `lib/pages/settings/network.dart` & `lib/foundation/js_engine.dart` | 修改代理/DNS 覆盖或重置 Dio 时同步调用 `RHttpAdapter.resetClient()`，确保新配置立即生效。 |
| `assets/init.js` | 修复 `Network.get` 与 `Network.delete` 调用 `sendRequest` 时漏传 `null` 导致 `extra` 错位到 `data` 参数的 Bug。 |

### 3.2 修复后的漫画源脚本（本仓库 `comic_sources/`）

| 文件 | 版本 | 核心改进 |
| --- | --- | --- |
| `comic_sources/copy_manga.js` | `1.5.0` | 1. **双通道架构（默认 `web_first`：网页端优先 + App API 自动互补）**：阅读章节优先走网页端 `contentKey` + 动态 `.disposablePass` AES-128-CBC 解密（含完整 PKCS7 去填充与密钥持久化缓存），连续翻话 0.5s~1.2s 加载且彻底规避 App API `210` 40 秒阻塞；支持在源设置中切换 `web_first` / `app_first` / `web_only` / `app_only`。<br>2. **完整 `loadInfo` 网页端回退**：当 App API 触发 `210` 时自动切至 `/comic/{id}` + `/comicdetail/{id}/chapters`，并内置 210 冷却窗口避免反复撞墙。<br>3. **修复 App API 协议与配置**：默认升级至最新官方版本 `3.1.1`、`api.copy202601.com`、`auto_clear_device_info: true`；修复 `refreshAppApi()` 持久化更新动态 API/App 版本/网页域名（`www.manga2026.xyz`）；`getReqID()` 增加 5 分钟缓存；修复 `sendComment` 异常抛出与静态属性引用；补充 `ComicDetails.url` 及 `comic.link`。 |
| `comic_sources/wnacg.js` | `1.1.0` | 1. **适配新版发布页**：依次尝试 `wn01.link`、`wnacglink.com`、`wnacglink.net` 及 `/config.json`，精准解析 `window.__INITIAL_CONFIG__.sites`（兼容 `DEFAULT_CONFIG` 与旧版 `<a>` 回退）。<br>2. **域名持久化 + 自动选择与故障转移**：刷新后的域名写入 `cached_domains` 持久化，默认选择 `auto` 模式并内置最新验证域名兜底；遇超时/403/5xx 自动切换下一条可用线路并记忆当前健康域名。<br>3. **URL 规范化与健壮性修复**：新增 `normalizeUrl` 彻底取代易截断的 `substring` 拼接；精准解析 `imglist` 并过滤占位提示图 `shoucang.jpg`；修复收藏夹 `.html.html` 拼写错误；所有 `HtmlDocument` 均用 `try/finally` 确保释放零泄漏；补充 `ComicDetails.url`、`comic.link` 与图片/缩略图 `Referer` 头。 |
| `comic_sources/index.json` | — | 提供完整的 33 个漫画源订阅清单：拷贝漫画（`1.5.0`）与绅士漫画（`1.1.0`）指向本仓库优化版，其余 31 个官方图源（禁漫、E-Hentai、Picacg、包子漫画、nhentai、MangaDex 等）直接引用上游 `venera-configs` jsDelivr 地址，切换订阅源后不丢失任何原有图源。 |

---

## 四、验证与实测结果

本次修复已完成 **Flutter 3.41.4 静态分析 + Dart 单元测试** 以及 **JS 漫画源离线单测 + 线上真实接口端到端验证**：

### 4.0 Flutter 客户端验证与 Linux 打包（Flutter 3.41.4）
- `flutter pub get`：全部依赖解析成功（`rhttp 0.15.1`、`dio 5.9.2` 及所有 git 依赖）。
- `flutter analyze`（本次修改/新增的 6 个 Dart 文件：`lib/network/app_dio.dart`、`lib/network/images.dart`、`lib/network/cache.dart`、`lib/foundation/js_engine.dart`、`lib/pages/settings/network.dart`、`test/network_fixes_test.dart`）：**`No issues found!`（0 error / 0 warning / 0 info）**；全仓 `flutter analyze` 仅剩 8 条原有文件的 `deprecated_member_use` info。
- `flutter test`：**9/9 全部通过**（含原有 `test/channel_test.dart` 5 项 + 新增 `test/network_fixes_test.dart` 4 项，覆盖 5s 缓存命中、流式图片请求跳过缓存、`HEAD` 校验失败防挂死恢复、`RHttpAdapter.resetClient()` 幂等重置）。
- **Linux x64 Release 打包（Debian 13 trixie）**：
  - `flutter build linux --release` 编译通过（含 Rust `librhttp.so` 4.7M 与 Flutter AOT `libapp.so` 13M），产物目录：`build/linux/x64/release/bundle/`（约 68 MB）。
  - 生成 Debian 安装包：`build/linux/x64/release/debian/venera_1.6.3_amd64.deb`（约 18.5 MB，`dpkg-deb --info` 校验通过）。

### 4.1 漫画源离线单元测试（全部通过）
- `assets/init.js` 语法检查：PASS
- `comic_sources/index.json` JSON 与版本校验：PASS
- `ComicSourceParser` 类声明与解析规则校验：PASS
- `wnacg.js` `normalizeUrl`（`////`、`//`、`https://`、末尾 `\`）边界用例：PASS
- `wnacg.js` 主域名超时自动故障转移至备用域名：PASS
- 两源 `comic.link.linkToId` 链接解析：PASS
- `copy_manga.js` AES-128-CBC 原始块 + PKCS7 手动去填充往返校验：PASS

### 4.2 线上端到端实测结果（全部通过）

1. **绅士漫画（`comic_sources/wnacg.js` v1.1.0）**
   - `init()` 自动刷新发布页成功提取 4 条最新可用域名：`www.wncomics.shop`、`www.wngallery.shop`、`www.pagewn.shop`、`www.wncomic.shop`。
   - 探索页成功加载 5 个分区，封面 URL 均规范化为 `https://...`。
   - **合集漫画（aid=408833）**：正确解析 8 话章节、第 1 话 24 张图片、`url=https://www.wncomics.shop/photos-index-aid-408833.html`。
   - **单行本漫画（aid=409087）**：正确解析封面、33 张图片（已过滤 `shoucang.jpg`）、`img[0]` 实测下载返回 HTTP 200（217,948 字节）。
   - `HtmlDocument` 泄漏检测：`created=7, disposed=7`（0 泄漏）。

2. **拷贝漫画（`comic_sources/copy_manga.js` v1.5.0）**
   - `refreshAppApi()` 自动同步：`apiUrl=https://api.copy202601.com`、`webDomain=www.manga2026.xyz`、`appVersion=3.1.1`。
   - 探索页 7 个分区正常加载。
   - `loadInfo("modujingbingdenuli")`（App API）：2.88s，3 个分组共 236 话，返回有效 `url`。
   - `loadInfoViaWeb("modujingbingdenuli")`（网页端回退路径）：**2.28s**，完整解析 3 个分组共 236 话、`subId` 与封面。
   - **连续加载 5 话实测（验证“看一话后下一话难加载”彻底修复）**：
     - 第 1 话：0.88s（61 页）
     - 第 2 话：0.93s（52 页）
     - 第 3 话：0.53s（23 页）
     - 第 4 话：1.21s（21 页）
     - 第 5 话：0.62s（23 页）
   - 抽样图片下载返回 HTTP 200（261,892 字节），`HtmlDocument` 泄漏检测：`created=1, disposed=1`（0 泄漏）。

---

## 五、使用与部署说明

1. **直接导入修复后的漫画源（立即可用，无需重编译 App）**
   - 方式 A（本地文件导入）：在 Venera App 中进入「漫画源」页面 → 点击「使用配置文件（Use a config file）」→ 分别选择本仓库中的 `comic_sources/copy_manga.js` 与 `comic_sources/wnacg.js`（若已安装旧版，请先删除旧版或直接覆盖内容后重载）。
   - 方式 B（订阅仓库列表）：将本次修改推送到你的 GitHub 仓库后，在 Venera「漫画源列表」的 Repo URL 填入：
     `https://raw.githubusercontent.com/HongShiyuan2020/venera/master/comic_sources/index.json`（或对应的 jsDelivr 加速地址）。
2. **获取客户端连接池、缓存修复与并发优化**
   - **Linux 桌面版**：已在本机（Debian 13 + Flutter 3.41.4）构建完成：
     - 可运行目录：`build/linux/x64/release/bundle/venera`
     - Debian 安装包：`build/linux/x64/release/debian/venera_1.6.3_amd64.deb`
   - **Android APK（通过 GitHub Actions 打包）**：
     - 已改造 `android/app/build.gradle` 支持签名配置安全回退，并在本机生成了已 gitignore 的自签名证书（`android/keystore.jks` + `android/key.properties`）。
     - 已新增独立工作流 `.github/workflows/build_android.yml`（仅构建 Android APK，避免触发 macOS/iOS 证书校验）。
     - 推送代码后，可在 GitHub 仓库 **Settings → Secrets and variables → Actions** 配置以下两个 Secret（不配置也会自动回退 debug 签名打包，配置后可保持后续覆盖安装签名一致）：
       - `ANDROID_KEYSTORE`：`base64 -w 0 android/keystore.jks` 的输出
       - `ANDROID_KEY_PROPERTIES`：`cat android/key.properties` 的内容
     - 进入 GitHub 仓库 **Actions → Build Android APK → Run workflow**，等待构建完成后下载 `venera-android-apks` 产物中的 `venera-1.6.3-arm64-v8a.apk`（或通用包 `venera-1.6.3.apk`）即可。
     - 注：由于签名证书与原官方作者不同，手机若装过官方原版 Venera，首次安装自签版需先备份数据并卸载原版。
   - **Windows 桌面版（通过 GitHub Actions 打包）**：
     - 已新增独立工作流 `.github/workflows/build_windows.yml`（使用 `windows-latest` + Flutter `3.41.4` + Rust `1.85.1` + Inno Setup，调用 `windows/build.py`）。
     - **MSVC 14.52 / Visual Studio 2026（VS 18）编译兼容修复**：GitHub Actions `windows-latest` 升级至 Visual Studio 18（MSVC `14.52.37025`）后，第三方插件 `flutter_inappwebview_windows` 与 `local_auth_windows` 引用的 `<experimental/coroutine>` 会触发硬错误 `error C2338: error STL1011`。
       - 已在 `windows/CMakeLists.txt` 顶层添加 `add_compile_definitions(_SILENCE_EXPERIMENTAL_COROUTINE_DEPRECATION_WARNINGS)`，向所有子项目及插件透传该宏以消除 `STL1011`。
       - 已为 `windows/build.py` 中的 `flutter build windows`、`tar`、`iscc` 补齐 `check=True`，并用 `try/finally` 确保 `windows/build.iss` 始终正确还原，避免编译失败后继续执行打包造成误导性报错。
     - 进入 GitHub 仓库 **Actions → Build Windows → Run workflow**，完成后下载 `venera-windows-build` 产物（含便携版 `Venera-1.6.3-windows.zip` 与安装包 `Venera-1.6.3-windows-installer.exe`）。

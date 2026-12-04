# Venera 本地收藏漫画无线同步：方案分析、架构设计与实现全过程记录

> 记录日期：2026-12-04  
> 适用项目：Venera（Flutter 跨平台客户端：Android / Linux / Windows / macOS / iOS）

---

## 一、背景与需求分析

Venera 的本地收藏数据存储在 SQLite 数据库 `local_favorite.db` 中（由 `LocalFavoritesManager` 管理），包含：
- 每个本地收藏夹对应一张独立的 SQLite 表（含 `id`、`name`、`author`、`type`、`tags`、`cover_path`、`time`、`display_order`、`translated_tags` 及追更扩展列）；
- `folder_order` 表（收藏夹排序）；
- `folder_sync` 表（本地收藏夹与在线漫画源收藏夹的绑定关系）。

### 现有同步/导出方式的局限
1. **WebDAV 全量数据同步（`lib/utils/data_sync.dart`）**：
   - 必须依赖外部 WebDAV 云盘或自建 NAS，配置门槛高；
   - 采用整库 `.venera` 压缩包覆盖策略（同时覆盖 `history.db`、`local_favorite.db`、`appdata.json`、`cookie.db`、`comic_source/`），无法仅针对本地收藏做增量合并，多端同时收藏极易互相覆盖丢失。
2. **单文件夹 JSON 手动导出/导入（`folderToJson` / `fromJson`）**：
   - 一次只能导出单个收藏夹，需手工传输文件；
   - 导出内容缺失收藏时间 `time`、展示排序 `display_order`、文件夹顺序 `folder_order` 及网络收藏夹关联 `folder_sync`；
   - 导入同名收藏夹时强制重命名为 `folder(0)`，无法合并去重。

### 核心目标
设计并实现一套**不依赖外部云服务、跨平台零原生插件编译风险、支持局域网自动发现与安全校验、支持双向无损合并**的本地收藏无线同步方案。

---

## 二、无线同步实现方案对比与选型

| 方案 | 原理 | 优点 | 缺点与风险 | 结论 |
| --- | --- | --- | --- | --- |
| **方案 A：局域网 Wi-Fi P2P（HTTP/JSON+GZIP + UDP 自动发现 + 内置 Web 端）** | 任一设备开启轻量 HTTP 服务与 UDP 局域网广播，另一台设备（或浏览器）在同一 Wi-Fi 下自动发现或手输 `IP:Port`，通过 6 位配对码校验后执行增量合并/拉取/推送/覆盖 | 1. **纯 Dart 标准库 `dart:io` 零新增第三方依赖**，天然兼容 Android / Linux / Windows / macOS / iOS；<br>2. 传输速度极快（局域网毫秒级 + GZIP 压缩）；<br>3. 支持双向合并、按收藏夹筛选与内置浏览器兜底；<br>4. 无需云端账号，数据不出局域网 | 需双端处于同一局域网（或热点 / Tailscale 等虚拟局域网）；部分开启 AP 隔离的公共 Wi-Fi 需回退手动输入 IP | **选为主力实现方案** |
| **方案 B：蓝牙（Classic / BLE）** | 通过蓝牙 RFCOMM 或 GATT 分片传输收藏数据 | 不依赖 Wi-Fi 路由器 | 带宽低、分包重组复杂；Windows/Linux/Android/iOS 蓝牙插件与权限碎片化严重，易破坏多平台构建 | 不选 |
| **方案 C：Wi-Fi Direct / P2P** | 设备直连创建点对点 Wi-Fi 通道 | 无需路由器 | iOS 不开放标准 Wi-Fi Direct API，桌面端（Linux/Windows/macOS）生态差且强依赖原生插件 | 不选 |
| **方案 D：mDNS / Bonjour 自动发现** | 基于多播 DNS 宣告服务 | 苹果生态原生支持较好 | 需引入第三方原生依赖，Windows/Android 多播锁与防火墙兼容问题较多 | 用纯 Dart UDP 广播 + 单播主动探测替代 |

---

## 三、架构与协议设计

### 3.1 分层模块架构

```text
┌───────────────────────────────────────────────────────────────────┐
│ UI 入口与交互层                                                    │
│  - lib/pages/wireless_sync_page.dart（连接同步 / 开启服务 双标签页）│
│  - 入口：收藏侧边栏菜单、设置→本地收藏、设置→App→数据               │
└───────────────────────────────┬───────────────────────────────────┘
                                │ ChangeNotifier
┌───────────────────────────────▼───────────────────────────────────┐
│ 无线同步核心引擎层 (lib/utils/wireless_favorites_sync.dart)        │
│  - WirelessFavoritesSyncService   应用级单例状态与日志管理         │
│  - WirelessFavoritesSyncServer    dart:io HttpServer + 内置 Web UI │
│  - WirelessFavoritesSyncClient    dart:io HttpClient (直连绕过代理)│
│  - WirelessFavoritesDiscovery     UDP 局域网广播 + 单播主动探测     │
│  - WirelessSyncNetworkHelper      网卡地址优先级筛选 / IP:Port 解析 │
└───────────────────────────────┬───────────────────────────────────┘
                                │ FavoritesSyncStore 接口
┌───────────────────────────────▼───────────────────────────────────┐
│ 纯数据模型 & SQLite 事务合并层                                     │
│  - lib/foundation/wireless_sync_models.dart（协议模型 & 名称校验） │
│  - lib/foundation/favorites.dart（单事务快照导出 & 增量/覆盖合并）  │
└───────────────────────────────────────────────────────────────────┘
```

### 3.2 传输协议与安全设计

#### 1. 端口与自动发现（UDP `24681`）
- **服务端宣告（`announce`）**：开启服务后每 2 秒向 `255.255.255.255` 及各私有网段定向广播地址（如 `192.168.x.255`）发送设备摘要（`deviceId`、`deviceName`、`platform`、`httpPort`、`folderCount`、`comicCount`），**绝不广播 PIN 或漫画内容**。
- **客户端探测 + 服务端单播回复（`discover` → unicast `announce`）**：客户端打开同步页或点击刷新时发送 `discover` 探测包；服务端收到后**直接向源地址单播回复**，显著提高路由器部分限制广播时的发现成功率。
- **跨平台绑定兼容**：Windows 下 `RawDatagramSocket.bind` 不支持 `reusePort: true`，按 `!Platform.isWindows` 动态降级，若默认 UDP 端口被占用则自动回退系统临时端口 `0`，且始终保留**手动输入 `IP:Port`** 兜底。

#### 2. HTTP REST + GZIP 同步接口（默认端口 `24680`，占用时自动分配）

| 接口 | 鉴权 | 说明 |
| --- | --- | --- |
| `GET /` | 公开页面（操作需 PIN） | 内置零外链响应式 Web 控制台，浏览器输入 6 位配对码即可导出全量 JSON 或上传合并收藏（兼容历史单文件夹 JSON 格式） |
| `GET /api/v1/ping` | 公开 | 返回设备基本信息与收藏总数，用于连通性探测 |
| `GET /api/v1/folders` | `X-Venera-Pin` | 返回远程收藏夹名称、漫画数量与网络绑定信息，供客户端按需勾选 |
| `GET /api/v1/favorites` | `X-Venera-Pin` | 导出收藏快照 JSON（支持 `?folders=a,b` 过滤及 GZIP 压缩） |
| `POST /api/v1/sync` | `X-Venera-Pin` | 执行四种同步模式，支持请求/响应双向 GZIP 压缩 |

#### 3. 四种同步模式
1. **`mergeTwoWay`（双向合并，默认推荐）**：客户端上传本地快照 → 服务端在单事务内合并并导出合并后的快照返回 → 客户端单事务合入。**1 次往返即可让双端收敛至完全一致的并集，且不删除任何已有收藏**。
2. **`pullMerge`（拉取并合并）**：从服务端拉取并合入本机，不改动服务端。
3. **`pushMerge`（推送并合并）**：将本机收藏推送并合入服务端，不改动本机。
4. **`pullOverwrite`（拉取并覆盖）**：以服务端为准覆盖本机同名收藏夹（UI 强制二次确认）。

#### 4. 安全与健壮性保障
- **6 位随机配对码（`Random.secure()`）**：每次启动自动生成，支持一键刷新。
- **常量时间比对（`_constantTimeEquals`）**：避免字符串短路比较带来的时序侧信道。
- **按 IP 暴力尝试限流**：单 IP 60 秒内连续输错 8 次 PIN 触发 `429 Too Many Requests` 锁定 60 秒；刷新配对码自动清空计数。
- **载荷上限与 GZIP 炸弹防护**：请求体与解压后字节流双层校验 50 MB 上限，超限返回 `413`。
- **不开放通配符 CORS**：防止本机浏览器访问第三方网页时恶意跨站探测局域网同步端口。
- **强制直连绕过代理（`HttpClient.findProxy = (_) => 'DIRECT'`）**：避免用户开启 Clash / v2ray 等系统代理时劫持局域网 `192.168.x.x` 请求导致同步失败。
- **关闭 `HttpClient.autoUncompress` 手动解压**：确保准确统计压缩后的真实网络流量，并避免与手动 `gzip.decode` 冲突触发双重解压异常。

### 3.3 数据库事务与跨端 `ComicType` 兼容设计

在审查 `lib/foundation/favorites.dart` 过程中发现三个关键工程问题，在实现中一并解决：
1. **避免逐条写入风暴**：原有 `addComic()` 每条记录都会独立提交 SQLite 事务并触发 `notifyListeners()`（进而触发 `DataSync` 的 WebDAV 上传监听）。新增的 `applySnapshot()` 将所有建表、插入、更新、`folder_sync` 与 `folder_order` 维护封装在**单次 `BEGIN TRANSACTION ... COMMIT` 事务**中，异常时完整 `ROLLBACK`，结束后同步重建 `counts` / `_hashedIds` 并仅触发**一次** `notifyListeners()`。
2. **跨端 `ComicType` 解析增强**：`LocalFavoritesManager` 原使用 `sourceKey.hashCode` 作为整型 `type`。无线同步快照同时携带 `type` 与可解析的 `sourceKey`（如 `"copy_manga"`、`"wnacg"`、`"local"`），接收端优先按 `sourceKey` 映射，未知图源回退原始 `type`，兼顾跨版本兼容与未安装图源的保留。
3. **冲突合并策略与表名防注入**：
   - 严格校验远程文件夹名（拒绝空名、含双引号 `"`、`folder_order`、`folder_sync` 及 `sqlite_*` 系统表名）；
   - 同文件夹内按 `(id, type)` 去重：新增漫画按 `newFavoriteAddTo` 配置追加到头部或尾部并保留相对顺序；已有漫画仅当对端 `time` 更新且元数据有变化时更新标题/作者/标签/封面；
   - 单次快照内的重复条目在导入阶段自动去重，确保统计数字精确无误。

---

## 四、代码改动清单

| 文件 | 类型 | 说明 |
| --- | --- | --- |
| `lib/foundation/wireless_sync_models.dart` | 新增 | 无线同步协议模型（`FavoritesSyncSnapshot`、`FavoritesSyncFolder`、`FavoritesSyncComic`、`FavoritesSyncMode`、`FavoritesSyncMergeResult`、`FavoritesSyncStore`）及安全文件夹名校验、历史单文件夹 JSON 兼容解析 |
| `lib/foundation/favorites.dart` | 修改 | 使 `LocalFavoritesManager` 实现 `FavoritesSyncStore`，新增原子事务版 `exportSnapshot`、`applySnapshot`、`listFolders` 及 `@visibleForTesting` 内存数据库构造工厂 |
| `lib/utils/wireless_favorites_sync.dart` | 新增 | 实现局域网网卡枚举与地址解析、`WirelessFavoritesSyncServer`（含内置 Web 控制台、PIN 限流、GZIP 编解码）、`WirelessFavoritesSyncClient`、`WirelessFavoritesDiscovery` 及 `WirelessFavoritesSyncService` 单例 |
| `lib/pages/wireless_sync_page.dart` | 新增 | 无线同步弹窗页面（双标签页：「连接同步」自动发现/手动输入/文件夹筛选/四种模式/结果统计 + 「开启服务」PIN 展示刷新/局域网地址复制/实时活动日志） |
| `lib/pages/favorites/favorites_page.dart`<br>`lib/pages/favorites/side_bar.dart` | 修改 | 在收藏页左侧边栏「本地」菜单中增加「无线同步」入口 |
| `lib/pages/settings/settings_page.dart`<br>`lib/pages/settings/local_favorites.dart`<br>`lib/pages/settings/app.dart` | 修改 | 在「设置 → 本地收藏」与「设置 → App → 数据」中增加「无线同步」快捷入口 |
| `assets/translation.json` | 修改 | 补充 59 条简体中文（`zh_CN`）与繁体中文（`zh_TW`）多语言词条 |
| `android/app/src/main/AndroidManifest.xml`<br>`ios/Runner/Info.plist`<br>`macos/Runner/Release.entitlements` | 修改 | 补齐跨平台局域网权限：Android 网络/Wi-Fi 多播权限与明文局域网通信配置、iOS `NSLocalNetworkUsageDescription`、macOS Release `com.apple.security.network.server` |
| `test/wireless_favorites_sync_test.dart` | 新增 | 13 项端到端与单元测试（覆盖地址解析、SQLite 真实内存库合并/覆盖/去重、HTTP+GZIP 四模式往返、PIN 鉴权与暴力限流、内置 Web 端与旧格式导入、UDP 探测单播回复） |

---

## 五、实现过程踩坑与修复记录

1. **`HttpClient.autoUncompress` 潜在双重解压隐患**：
   - Dart `dart:io` 的 `HttpClient` 默认开启 `autoUncompress = true`，会对带 `Content-Encoding: gzip` 的响应流自动解压；若客户端代码同时根据响应头再次调用 `gzip.decode`，大于压缩阈值（512B）的响应会直接抛出解压异常。
   - **解决**：显式设置 `client.autoUncompress = false`，既消除双重解压，又能精确记录压缩后的真实传输字节数，并在解压流阶段实施 50 MB 防 GZIP 炸弹上限检查。
2. **远程快照重复条目与 `folder_order` 顺序维护**：
   - 在实现合并循环初版时发现：若远程快照内含重复 `(id, type)`，向 `existingMap` 回填占位行可能导致二次读取列失败。
   - **解决**：独立维护 `seenRemoteKeys` 集合进行前置去重，并将 `folder_order` 合并逻辑简化为“保留本地原有顺序 → 追加远程新增文件夹（按远程顺序）”。
3. **`flutter analyze` 发现的导入细节**：
   - Dart 3.11 标记通过 `dart:io` 间接引用 `BytesBuilder` 为 `deprecated_export_use`，在 `lib/utils/wireless_favorites_sync.dart` 显式导入 `dart:typed_data` 消除全部警告；
   - `wireless_sync_page.dart` 补充导入 `package:venera/foundation/app.dart` 以获取 `context.showMessage` / `context.colorScheme` 扩展方法。

---

## 六、验证结果

验证环境：Flutter `3.41.4` / Dart `3.11.1`（Linux x64）。

1. **静态分析（`flutter analyze`）**：
   - 针对本次新增与修改的全部 7 个核心 Dart 文件执行分析：
     ```bash
     flutter analyze \
       lib/foundation/wireless_sync_models.dart \
       lib/foundation/favorites.dart \
       lib/utils/wireless_favorites_sync.dart \
       lib/pages/wireless_sync_page.dart \
       lib/pages/favorites/favorites_page.dart \
       lib/pages/settings/settings_page.dart \
       test/wireless_favorites_sync_test.dart
     ```
   - 结果：**`No issues found!`**（0 error / 0 warning / 0 info）。
2. **自动化测试（`flutter test -r expanded`）**：
   - 全仓 **22/22 全部通过**（含原有 9 项测试 + 本次新增 13 项无线同步测试）：
     - 地址解析与非法输入过滤：PASS
     - 非法/保留收藏夹名拦截：PASS
     - 历史单文件夹 JSON 格式兼容解析：PASS
     - 真实 SQLite 内存库合并（新增文件夹、按时间戳更新较新元数据、保留原有网络收藏夹绑定、精准计数）：PASS
     - 单次快照重复漫画去重：PASS
     - 覆盖模式与指定收藏夹过滤：PASS
     - HTTP `/api/v1/ping` 无敏感信息泄露：PASS
     - HTTP + GZIP 双向合并（30 + 21 部漫画，双端最终收敛至 51 部一致）：PASS
     - 单向拉取合并（`pullMerge`）与单向推送合并（`pushMerge` + 文件夹筛选）：PASS
     - 拉取覆盖（`pullOverwrite` + 文件夹筛选）：PASS
     - PIN 鉴权（`401`）、8 次错误触发防暴力锁定（`429`）及刷新配对码解锁：PASS
     - 内置 Web 控制台 HTML 响应及浏览器上传旧格式单文件夹 JSON 合并：PASS
     - UDP `discover` 探测与服务端单播 `announce` 响应：PASS

---

## 七、使用指南

### 场景 1：两台 Venera 设备无线同步（如手机 ↔ 电脑 / 平板）
1. 确保两台设备连接同一 Wi-Fi（或开启手机热点互联）。
2. 在 **设备 A** 打开 Venera → 进入 **收藏 → 左侧边栏「本地」右上角菜单 → 无线同步**（或 **设置 → 本地收藏 → 无线同步**）。
3. 切换到 **「开启服务」** 标签页 → 点击 **「启动服务」**，界面会显示 6 位配对码与局域网 `IP:端口`。
4. 在 **设备 B** 打开 **无线同步**（默认进入 **「连接同步」** 标签页）：
   - 等待 1~2 秒在「附近设备」列表中点击设备 A（或手动输入 `IP:端口`）；
   - 输入设备 A 上显示的 **6 位配对码**；
   - 选择同步模式（默认推荐 **双向合并**），按需点击「获取收藏夹」筛选部分收藏夹；
   - 点击 **「开始无线同步」** 即可毫秒级完成同步并查看增删更新统计。

### 场景 2：通过任意浏览器无线备份/恢复本地收藏
1. 在 Venera 中开启 **「开启服务」**。
2. 在同一 Wi-Fi 下的电脑/手机浏览器打开提示的 `http://<IP>:<端口>` 地址。
3. 输入 6 位配对码，即可一键下载全部本地收藏 JSON，或将 JSON 文件直接上传合并回 Venera。

import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:flutter/foundation.dart';
import 'package:uuid/uuid.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/log.dart';
import 'package:venera/foundation/wireless_sync_models.dart';

const int kDefaultWirelessSyncPort = 24680;
const int kWirelessDiscoveryPort = 24681;
const String kWirelessDiscoveryMagic = 'VENERA_FAV_SYNC_V1';
const int kMaxSyncBodyBytes = 50 * 1024 * 1024;
const int kMaxFailedPinAttempts = 8;
const Duration kPinLockoutDuration = Duration(seconds: 60);

class WirelessSyncException implements Exception {
  final String message;
  final int? statusCode;

  const WirelessSyncException(this.message, {this.statusCode});

  @override
  String toString() => message;
}

class WirelessSyncPeer {
  final String deviceId;
  final String deviceName;
  final String platform;
  final String host;
  final int port;
  final int folderCount;
  final int comicCount;
  final DateTime lastSeen;

  const WirelessSyncPeer({
    required this.deviceId,
    required this.deviceName,
    required this.platform,
    required this.host,
    required this.port,
    required this.folderCount,
    required this.comicCount,
    required this.lastSeen,
  });

  String get address => '$host:$port';
}

class WirelessSyncTransferReport {
  final FavoritesSyncMode mode;
  final String peerName;
  final String peerAddress;
  final FavoritesSyncMergeResult? localResult;
  final FavoritesSyncMergeResult? remoteResult;
  final int bytesSent;
  final int bytesReceived;
  final Duration duration;
  final DateTime completedAt;

  const WirelessSyncTransferReport({
    required this.mode,
    required this.peerName,
    required this.peerAddress,
    this.localResult,
    this.remoteResult,
    required this.bytesSent,
    required this.bytesReceived,
    required this.duration,
    required this.completedAt,
  });
}

class WirelessSyncLogEntry {
  final DateTime time;
  final String message;
  final bool isError;

  const WirelessSyncLogEntry({
    required this.time,
    required this.message,
    this.isError = false,
  });
}

class WirelessSyncNetworkHelper {
  const WirelessSyncNetworkHelper._();

  static String get platformName {
    if (Platform.isAndroid) return 'android';
    if (Platform.isIOS) return 'ios';
    if (Platform.isWindows) return 'windows';
    if (Platform.isMacOS) return 'macos';
    if (Platform.isLinux) return 'linux';
    return Platform.operatingSystem;
  }

  static String defaultDeviceName() {
    String host = '';
    try {
      host = Platform.localHostname.trim();
    } catch (_) {}
    final platform = switch (platformName) {
      'android' => 'Android',
      'ios' => 'iOS',
      'windows' => 'Windows',
      'macos' => 'macOS',
      'linux' => 'Linux',
      _ => 'Venera',
    };
    if (host.isEmpty || host.toLowerCase() == 'localhost') {
      return 'Venera ($platform)';
    }
    return '$host ($platform)';
  }

  static bool isPrivateIPv4(String ip) {
    final parts = ip.split('.');
    if (parts.length != 4) return false;
    final a = int.tryParse(parts[0]);
    final b = int.tryParse(parts[1]);
    if (a == null || b == null) return false;
    if (a == 192 && b == 168) return true;
    if (a == 10) return true;
    if (a == 172 && b >= 16 && b <= 31) return true;
    return false;
  }

  static bool isLinkLocalIPv4(String ip) => ip.startsWith('169.254.');

  static int _scoreInterface(String ifaceName, String ip) {
    int score = 0;
    final lower = ifaceName.toLowerCase();
    if (isPrivateIPv4(ip)) score += 100;
    if (ip.startsWith('192.168.')) score += 30;
    if (lower.startsWith('wl') ||
        lower.startsWith('wi-fi') ||
        lower.startsWith('wifi') ||
        lower.startsWith('en') ||
        lower.startsWith('eth')) {
      score += 20;
    }
    if (lower.contains('docker') ||
        lower.contains('br-') ||
        lower.contains('veth') ||
        lower.contains('virbr') ||
        lower.contains('vmnet') ||
        lower.contains('vbox') ||
        lower.contains('tun') ||
        lower.contains('tap')) {
      score -= 80;
    }
    if (isLinkLocalIPv4(ip)) score -= 120;
    return score;
  }

  static Future<List<String>> listLocalIPv4Addresses() async {
    try {
      final interfaces = await NetworkInterface.list(
        type: InternetAddressType.IPv4,
        includeLoopback: false,
        includeLinkLocal: false,
      );
      final candidates = <(int, String)>[];
      final seen = <String>{};
      for (final iface in interfaces) {
        for (final addr in iface.addresses) {
          final ip = addr.address;
          if (seen.add(ip)) {
            candidates.add((_scoreInterface(iface.name, ip), ip));
          }
        }
      }
      candidates.sort((a, b) => b.$1.compareTo(a.$1));
      return candidates.map((e) => e.$2).toList();
    } catch (e) {
      Log.warning('WirelessSync', 'Failed to list network interfaces: $e');
      return [];
    }
  }

  static Future<List<InternetAddress>> listBroadcastAddresses() async {
    final result = <String, InternetAddress>{
      '255.255.255.255': InternetAddress('255.255.255.255'),
    };
    final ips = await listLocalIPv4Addresses();
    for (final ip in ips) {
      if (!isPrivateIPv4(ip)) continue;
      final parts = ip.split('.');
      if (parts.length == 4) {
        final bcast = '${parts[0]}.${parts[1]}.${parts[2]}.255';
        result[bcast] = InternetAddress(bcast);
      }
    }
    return result.values.toList();
  }

  static (String host, int port)? parseHostAndPort(
    String input, {
    int defaultPort = kDefaultWirelessSyncPort,
  }) {
    var trimmed = input.trim();
    if (trimmed.isEmpty) return null;
    if (trimmed.startsWith('http://')) {
      trimmed = trimmed.substring(7);
    } else if (trimmed.startsWith('https://')) {
      trimmed = trimmed.substring(8);
    }
    final slashIndex = trimmed.indexOf('/');
    if (slashIndex >= 0) {
      trimmed = trimmed.substring(0, slashIndex);
    }
    if (trimmed.isEmpty) return null;

    // Handle IPv6 bracket notation [::1]:port
    if (trimmed.startsWith('[')) {
      final closeIdx = trimmed.indexOf(']');
      if (closeIdx < 0) return null;
      final host = trimmed.substring(1, closeIdx).trim();
      if (host.isEmpty) return null;
      final rest = trimmed.substring(closeIdx + 1);
      if (rest.isEmpty) return (host, defaultPort);
      if (!rest.startsWith(':')) return null;
      final port = int.tryParse(rest.substring(1));
      if (port == null || port <= 0 || port > 65535) return null;
      return (host, port);
    }

    final colonIdx = trimmed.lastIndexOf(':');
    if (colonIdx < 0) {
      return (trimmed, defaultPort);
    }
    final host = trimmed.substring(0, colonIdx).trim();
    final port = int.tryParse(trimmed.substring(colonIdx + 1).trim());
    if (host.isEmpty || port == null || port <= 0 || port > 65535) {
      return null;
    }
    return (host, port);
  }
}

class _FailedPinRecord {
  int count = 0;
  DateTime windowStart = DateTime.now();
  DateTime? lockedUntil;
}

class WirelessFavoritesSyncServer {
  final FavoritesSyncStore store;
  final String deviceId;
  final String deviceName;
  final int preferredPort;
  final int discoveryPort;
  final bool enableDiscovery;
  final void Function(String message, {bool isError})? onActivity;

  HttpServer? _httpServer;
  RawDatagramSocket? _udpSocket;
  Timer? _announceTimer;
  String _pin = '';
  int _port = 0;
  final Map<String, _FailedPinRecord> _failedPins = {};

  WirelessFavoritesSyncServer({
    required this.store,
    required this.deviceId,
    required this.deviceName,
    this.preferredPort = kDefaultWirelessSyncPort,
    this.discoveryPort = kWirelessDiscoveryPort,
    this.enableDiscovery = true,
    this.onActivity,
  });

  bool get isRunning => _httpServer != null;
  int get port => _port;
  String get pin => _pin;

  static String generatePin() {
    final rng = Random.secure();
    final code = rng.nextInt(1000000);
    return code.toString().padLeft(6, '0');
  }

  static bool _constantTimeEquals(String a, String b) {
    final aBytes = utf8.encode(a);
    final bBytes = utf8.encode(b);
    final maxLen = max(aBytes.length, bBytes.length);
    int diff = aBytes.length ^ bBytes.length;
    for (var i = 0; i < maxLen; i++) {
      final av = i < aBytes.length ? aBytes[i] : 0;
      final bv = i < bBytes.length ? bBytes[i] : 0;
      diff |= av ^ bv;
    }
    return diff == 0;
  }

  Future<void> start({int? port, String? customPin}) async {
    if (isRunning) return;
    _pin = (customPin != null && customPin.isNotEmpty)
        ? customPin
        : generatePin();
    _failedPins.clear();

    final targetPort = port ?? preferredPort;
    try {
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, targetPort);
    } on SocketException {
      if (port != null) {
        rethrow;
      }
      _httpServer = await HttpServer.bind(InternetAddress.anyIPv4, 0);
    }
    _port = _httpServer!.port;
    _httpServer!.listen(
      _handleRequest,
      onError: (Object e, StackTrace s) {
        Log.error('WirelessSyncServer', e.toString(), s);
        onActivity?.call('Server error: $e', isError: true);
      },
    );

    if (enableDiscovery) {
      await _startDiscoveryBeacon();
    }
    onActivity?.call('Sync server started on port $_port');
  }

  void regeneratePin() {
    _pin = generatePin();
    _failedPins.clear();
    onActivity?.call('Pairing PIN refreshed');
  }

  Future<void> stop() async {
    _announceTimer?.cancel();
    _announceTimer = null;
    _udpSocket?.close();
    _udpSocket = null;
    final server = _httpServer;
    _httpServer = null;
    _port = 0;
    if (server != null) {
      await server.close(force: true);
      onActivity?.call('Sync server stopped');
    }
  }

  Future<void> _startDiscoveryBeacon() async {
    try {
      _udpSocket = await _bindUdpSocket(discoveryPort);
      _udpSocket!.broadcastEnabled = true;
      _udpSocket!.listen(
        (event) {
          if (event != RawSocketEvent.read) return;
          final datagram = _udpSocket?.receive();
          if (datagram == null) return;
          _handleUdpDatagram(datagram);
        },
        onError: (Object e) {
          Log.warning('WirelessSyncServer', 'UDP socket error: $e');
        },
      );
      await _sendAnnounceBroadcast();
      _announceTimer = Timer.periodic(
        const Duration(seconds: 2),
        (_) => _sendAnnounceBroadcast(),
      );
    } catch (e) {
      Log.warning('WirelessSyncServer', 'UDP discovery disabled: $e');
    }
  }

  Future<RawDatagramSocket> _bindUdpSocket(int port) async {
    try {
      return await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        port,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
    } catch (_) {
      try {
        return await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          port,
          reuseAddress: true,
        );
      } catch (_) {
        return await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      }
    }
  }

  Uint8List _buildAnnouncePayload() {
    final folders = store.listFolders();
    final payload = {
      'magic': kWirelessDiscoveryMagic,
      'type': 'announce',
      'protocolVersion': kWirelessSyncProtocolVersion,
      'deviceId': deviceId,
      'deviceName': deviceName,
      'platform': WirelessSyncNetworkHelper.platformName,
      'httpPort': _port,
      'folderCount': folders.length,
      'comicCount': store.totalUniqueComics,
    };
    return Uint8List.fromList(utf8.encode(jsonEncode(payload)));
  }

  Future<void> _sendAnnounceBroadcast() async {
    final socket = _udpSocket;
    if (socket == null || !isRunning) return;
    final bytes = _buildAnnouncePayload();
    final targets = await WirelessSyncNetworkHelper.listBroadcastAddresses();
    for (final target in targets) {
      try {
        socket.send(bytes, target, discoveryPort);
      } catch (_) {}
    }
  }

  void _handleUdpDatagram(Datagram datagram) {
    try {
      final decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['magic'] != kWirelessDiscoveryMagic) return;
      if (decoded['deviceId'] == deviceId) return;
      if (decoded['type'] == 'discover') {
        final bytes = _buildAnnouncePayload();
        _udpSocket?.send(bytes, datagram.address, datagram.port);
      }
    } catch (_) {}
  }

  Future<void> _handleRequest(HttpRequest request) async {
    final path = request.uri.path;
    final method = request.method.toUpperCase();
    final remoteIp =
        request.connectionInfo?.remoteAddress.address ?? 'unknown';

    try {
      if (path == '/' && method == 'GET') {
        await _sendHtml(request, _buildWebConsoleHtml());
        return;
      }

      if (path == '/api/v1/ping' && method == 'GET') {
        final folders = store.listFolders();
        await _sendJson(request, HttpStatus.ok, {
          'app': 'venera',
          'protocolVersion': kWirelessSyncProtocolVersion,
          'deviceId': deviceId,
          'deviceName': deviceName,
          'platform': WirelessSyncNetworkHelper.platformName,
          'httpPort': _port,
          'folderCount': folders.length,
          'comicCount': store.totalUniqueComics,
          'requiresPin': true,
          'timestamp': DateTime.now().toUtc().toIso8601String(),
        });
        return;
      }

      if (path.startsWith('/api/v1/')) {
        final authError = _verifyPin(request, remoteIp);
        if (authError != null) {
          await _sendJson(request, authError.$1, {'error': authError.$2});
          return;
        }
      }

      if (path == '/api/v1/folders' && method == 'GET') {
        final folders = store.listFolders();
        await _sendJson(request, HttpStatus.ok, {
          'deviceId': deviceId,
          'deviceName': deviceName,
          'totalComics': store.totalUniqueComics,
          'folders': folders.map((e) => e.toJson()).toList(),
        });
        return;
      }

      if (path == '/api/v1/favorites' && method == 'GET') {
        final foldersParam = request.uri.queryParameters['folders'];
        Set<String>? filter;
        if (foldersParam != null && foldersParam.trim().isNotEmpty) {
          filter = foldersParam
              .split(',')
              .map((e) => e.trim())
              .where((e) => e.isNotEmpty)
              .toSet();
        }
        final snapshot = store.exportSnapshot(
          deviceId: deviceId,
          deviceName: deviceName,
          folderFilter: filter,
        );
        onActivity?.call(
          'Sent ${snapshot.totalComics} comics (${snapshot.folders.length} folders) to $remoteIp',
        );
        await _sendJson(request, HttpStatus.ok, snapshot.toJson());
        return;
      }

      if (path == '/api/v1/sync' && method == 'POST') {
        await _handleSyncPost(request, remoteIp);
        return;
      }

      if (path.startsWith('/api/v1/')) {
        await _sendJson(request, HttpStatus.methodNotAllowed, {
          'error': 'Unsupported endpoint or method',
        });
      } else {
        await _sendJson(request, HttpStatus.notFound, {'error': 'Not found'});
      }
    } on _PayloadTooLargeException {
      await _sendJson(request, HttpStatus.requestEntityTooLarge, {
        'error': 'Payload too large',
      });
    } on FormatException catch (e) {
      await _sendJson(request, HttpStatus.badRequest, {
        'error': 'Invalid request payload: ${e.message}',
      });
    } catch (e, s) {
      Log.error('WirelessSyncServer', 'Request failed on $path: $e', s);
      onActivity?.call('Request error from $remoteIp: $e', isError: true);
      await _sendJson(request, HttpStatus.internalServerError, {
        'error': 'Internal server error',
      });
    }
  }

  (int, String)? _verifyPin(HttpRequest request, String remoteIp) {
    final now = DateTime.now();
    final record = _failedPins[remoteIp];
    if (record != null && record.lockedUntil != null) {
      if (now.isBefore(record.lockedUntil!)) {
        final remaining = record.lockedUntil!.difference(now).inSeconds + 1;
        return (
          HttpStatus.tooManyRequests,
          'Too many invalid PIN attempts. Retry in ${remaining}s.',
        );
      } else {
        _failedPins.remove(remoteIp);
      }
    }

    final providedPin = request.headers.value('x-venera-pin')?.trim() ?? '';
    if (!_constantTimeEquals(providedPin, _pin)) {
      final rec = _failedPins.putIfAbsent(remoteIp, _FailedPinRecord.new);
      if (now.difference(rec.windowStart) > kPinLockoutDuration) {
        rec.count = 0;
        rec.windowStart = now;
      }
      rec.count++;
      if (rec.count >= kMaxFailedPinAttempts) {
        rec.lockedUntil = now.add(kPinLockoutDuration);
      }
      onActivity?.call(
        'Rejected unauthorized request from $remoteIp (invalid PIN)',
        isError: true,
      );
      return (HttpStatus.unauthorized, 'Invalid pairing PIN');
    }

    _failedPins.remove(remoteIp);
    return null;
  }

  Future<void> _handleSyncPost(HttpRequest request, String remoteIp) async {
    final bodyBytes = await _readRequestBytes(request);
    final decoded = jsonDecode(utf8.decode(bodyBytes));
    if (decoded is! Map<String, dynamic>) {
      throw const FormatException('Expected JSON object');
    }

    final mode = FavoritesSyncMode.fromWireValue(decoded['mode']?.toString());
    final rawSelected = decoded['selectedFolders'];
    Set<String>? selectedFolders;
    if (rawSelected is List) {
      selectedFolders = rawSelected
          .map((e) => e.toString())
          .where((e) => e.isNotEmpty)
          .toSet();
    }

    FavoritesSyncMergeResult? serverResult;
    FavoritesSyncSnapshot? responseSnapshot;

    if (mode == FavoritesSyncMode.mergeTwoWay ||
        mode == FavoritesSyncMode.pushMerge) {
      final rawSnapshot = decoded['snapshot'];
      if (rawSnapshot is! Map) {
        throw const FormatException('Missing snapshot payload');
      }
      final clientSnapshot = FavoritesSyncSnapshot.fromJson(
        Map<String, dynamic>.from(rawSnapshot),
      );
      serverResult = store.applySnapshot(
        clientSnapshot,
        overwriteFolders: false,
        folderFilter: selectedFolders,
      );
      onActivity?.call(
        'Merged from ${clientSnapshot.deviceName} ($remoteIp): '
        '+${serverResult.comicsAdded} added, ~${serverResult.comicsUpdated} updated',
      );
    }

    if (mode == FavoritesSyncMode.mergeTwoWay ||
        mode == FavoritesSyncMode.pullMerge ||
        mode == FavoritesSyncMode.pullOverwrite) {
      responseSnapshot = store.exportSnapshot(
        deviceId: deviceId,
        deviceName: deviceName,
        folderFilter: selectedFolders,
      );
      if (mode != FavoritesSyncMode.mergeTwoWay) {
        onActivity?.call(
          'Sent ${responseSnapshot.totalComics} comics to $remoteIp (${mode.wireValue})',
        );
      }
    }

    await _sendJson(request, HttpStatus.ok, {
      'protocolVersion': kWirelessSyncProtocolVersion,
      'mode': mode.wireValue,
      'deviceId': deviceId,
      'deviceName': deviceName,
      if (serverResult != null) 'serverResult': serverResult.toJson(),
      if (responseSnapshot != null) 'snapshot': responseSnapshot.toJson(),
    });
  }

  Future<Uint8List> _readRequestBytes(HttpRequest request) async {
    final isGzip = (request.headers.value(HttpHeaders.contentEncodingHeader) ??
            '')
        .toLowerCase()
        .contains('gzip');

    final rawBuilder = BytesBuilder(copy: false);
    int rawLen = 0;
    await for (final chunk in request) {
      rawLen += chunk.length;
      if (rawLen > kMaxSyncBodyBytes) {
        throw const _PayloadTooLargeException();
      }
      rawBuilder.add(chunk);
    }
    final rawBytes = rawBuilder.takeBytes();
    if (!isGzip) {
      return rawBytes;
    }

    final decodedBuilder = BytesBuilder(copy: false);
    int decodedLen = 0;
    final stream = Stream<List<int>>.value(rawBytes).transform(gzip.decoder);
    await for (final chunk in stream) {
      decodedLen += chunk.length;
      if (decodedLen > kMaxSyncBodyBytes) {
        throw const _PayloadTooLargeException();
      }
      decodedBuilder.add(chunk);
    }
    return decodedBuilder.takeBytes();
  }

  Future<void> _sendJson(
    HttpRequest request,
    int statusCode,
    Map<String, dynamic> body,
  ) async {
    final response = request.response;
    response.statusCode = statusCode;
    response.headers.contentType = ContentType.json;
    response.headers.set('Cache-Control', 'no-store');
    final encoded = utf8.encode(jsonEncode(body));
    final acceptEncoding =
        (request.headers.value(HttpHeaders.acceptEncodingHeader) ?? '')
            .toLowerCase();
    if (acceptEncoding.contains('gzip') && encoded.length > 512) {
      final compressed = gzip.encode(encoded);
      response.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
      response.contentLength = compressed.length;
      response.add(compressed);
    } else {
      response.contentLength = encoded.length;
      response.add(encoded);
    }
    await response.close();
  }

  Future<void> _sendHtml(HttpRequest request, String html) async {
    final response = request.response;
    response.statusCode = HttpStatus.ok;
    response.headers.contentType = ContentType.html;
    response.headers.set('Cache-Control', 'no-store');
    final encoded = utf8.encode(html);
    response.contentLength = encoded.length;
    response.add(encoded);
    await response.close();
  }

  String _buildWebConsoleHtml() {
    final escapedName = const HtmlEscape().convert(deviceName);
    return '''<!DOCTYPE html>
<html lang="zh-CN">
<head>
<meta charset="utf-8" />
<meta name="viewport" content="width=device-width, initial-scale=1" />
<title>Venera Wireless Favorites Sync</title>
<style>
  :root { color-scheme: light dark; font-family: system-ui, -apple-system, sans-serif; }
  body { max-width: 640px; margin: 24px auto; padding: 0 16px; line-height: 1.5; }
  .card { border: 1px solid rgba(128,128,128,.3); border-radius: 12px; padding: 16px; margin-bottom: 16px; }
  h1 { font-size: 1.35rem; margin: 0 0 8px; }
  h2 { font-size: 1.05rem; margin: 0 0 12px; }
  label { display: block; font-weight: 600; margin-bottom: 6px; }
  input[type=text], input[type=file] { width: 100%; box-sizing: border-box; padding: 10px; border-radius: 8px; border: 1px solid rgba(128,128,128,.4); margin-bottom: 12px; }
  button { padding: 10px 16px; border-radius: 8px; border: none; background: #2563eb; color: #fff; font-weight: 600; cursor: pointer; margin-right: 8px; margin-bottom: 8px; }
  button:disabled { opacity: .5; cursor: not-allowed; }
  #status { white-space: pre-wrap; font-family: ui-monospace, monospace; font-size: .9rem; }
</style>
</head>
<body>
  <div class="card">
    <h1>Venera 无线收藏同步</h1>
    <div>设备：$escapedName</div>
  </div>
  <div class="card">
    <label for="pin">配对码 (6 位 PIN)</label>
    <input id="pin" type="text" inputmode="numeric" maxlength="6" placeholder="请输入 Venera 上显示的 6 位配对码" />
    <button onclick="checkFolders()">连接查看收藏夹</button>
    <button onclick="downloadBackup()">导出全部收藏 JSON</button>
  </div>
  <div class="card">
    <h2>从浏览器上传并合并收藏 JSON</h2>
    <input id="fileInput" type="file" accept=".json,application/json" />
    <button onclick="uploadAndMerge()">上传合并到此设备</button>
  </div>
  <div class="card">
    <h2>状态</h2>
    <div id="status">等待操作...</div>
  </div>
<script>
const statusEl = document.getElementById('status');
function setStatus(msg) { statusEl.textContent = msg; }
function getPin() { return document.getElementById('pin').value.trim(); }
async function checkFolders() {
  try {
    const res = await fetch('/api/v1/folders', { headers: { 'X-Venera-Pin': getPin() } });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || res.statusText);
    const lines = data.folders.map(f => '- ' + f.name + ' (' + f.count + ')');
    setStatus('连接成功！共 ' + data.folders.length + ' 个收藏夹，' + data.totalComics + ' 部漫画：\\n' + lines.join('\\n'));
  } catch (e) { setStatus('失败: ' + e.message); }
}
async function downloadBackup() {
  try {
    const res = await fetch('/api/v1/favorites', { headers: { 'X-Venera-Pin': getPin() } });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || res.statusText);
    const blob = new Blob([JSON.stringify(data, null, 2)], { type: 'application/json' });
    const a = document.createElement('a');
    a.href = URL.createObjectURL(blob);
    a.download = 'venera_favorites_' + new Date().toISOString().slice(0,10) + '.json';
    a.click();
    setStatus('已导出 ' + data.folders.length + ' 个收藏夹。');
  } catch (e) { setStatus('导出失败: ' + e.message); }
}
async function uploadAndMerge() {
  try {
    const file = document.getElementById('fileInput').files[0];
    if (!file) throw new Error('请先选择 JSON 文件');
    const json = JSON.parse(await file.text());
    const res = await fetch('/api/v1/sync', {
      method: 'POST',
      headers: { 'Content-Type': 'application/json', 'X-Venera-Pin': getPin() },
      body: JSON.stringify({ mode: 'pushMerge', snapshot: json })
    });
    const data = await res.json();
    if (!res.ok) throw new Error(data.error || res.statusText);
    const r = data.serverResult || {};
    setStatus('合并完成：新增收藏夹 ' + (r.foldersCreated || 0) + '，新增漫画 ' + (r.comicsAdded || 0) + '，更新 ' + (r.comicsUpdated || 0));
  } catch (e) { setStatus('上传失败: ' + e.message); }
}
</script>
</body>
</html>''';
  }
}

class _PayloadTooLargeException implements Exception {
  const _PayloadTooLargeException();
}

class WirelessFavoritesSyncClient {
  final Duration timeout;

  const WirelessFavoritesSyncClient({
    this.timeout = const Duration(seconds: 15),
  });

  HttpClient _createClient() {
    final client = HttpClient();
    client.connectionTimeout = const Duration(seconds: 6);
    client.autoUncompress = false;
    // Bypass any configured system/VPN HTTP proxy for direct LAN sync
    client.findProxy = (_) => 'DIRECT';
    return client;
  }

  Future<WirelessSyncPeer> ping(String host, int port) async {
    final client = _createClient();
    try {
      final uri = Uri(scheme: 'http', host: host, port: port, path: '/api/v1/ping');
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');
      final response = await request.close().timeout(timeout);
      final json = await _decodeJsonResponse(response);
      if (json['app'] != 'venera') {
        throw const WirelessSyncException('Target is not a Venera sync server');
      }
      return WirelessSyncPeer(
        deviceId: (json['deviceId'] ?? '').toString(),
        deviceName: (json['deviceName'] ?? host).toString(),
        platform: (json['platform'] ?? 'unknown').toString(),
        host: host,
        port: (json['httpPort'] as num?)?.toInt() ?? port,
        folderCount: (json['folderCount'] as num?)?.toInt() ?? 0,
        comicCount: (json['comicCount'] as num?)?.toInt() ?? 0,
        lastSeen: DateTime.now(),
      );
    } on SocketException catch (e) {
      throw WirelessSyncException('Cannot connect to $host:$port (${e.message})');
    } on TimeoutException {
      throw WirelessSyncException('Connection timed out ($host:$port)');
    } finally {
      client.close(force: true);
    }
  }

  Future<List<FavoritesFolderBrief>> fetchFolders({
    required String host,
    required int port,
    required String pin,
  }) async {
    final client = _createClient();
    try {
      final uri =
          Uri(scheme: 'http', host: host, port: port, path: '/api/v1/folders');
      final request = await client.getUrl(uri).timeout(timeout);
      request.headers.set('X-Venera-Pin', pin.trim());
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');
      final response = await request.close().timeout(timeout);
      final json = await _decodeJsonResponse(response);
      final rawFolders = json['folders'];
      if (rawFolders is! List) return [];
      return rawFolders
          .whereType<Map>()
          .map(
            (e) => FavoritesFolderBrief.fromJson(Map<String, dynamic>.from(e)),
          )
          .toList();
    } on SocketException catch (e) {
      throw WirelessSyncException('Cannot connect to $host:$port (${e.message})');
    } on TimeoutException {
      throw WirelessSyncException('Connection timed out ($host:$port)');
    } finally {
      client.close(force: true);
    }
  }

  Future<WirelessSyncTransferReport> syncWithPeer({
    required FavoritesSyncStore store,
    required String deviceId,
    required String deviceName,
    required String host,
    required int port,
    required String pin,
    required FavoritesSyncMode mode,
    Set<String>? selectedFolders,
  }) async {
    final sw = Stopwatch()..start();
    final client = _createClient();
    try {
      final uri =
          Uri(scheme: 'http', host: host, port: port, path: '/api/v1/sync');
      final request = await client.postUrl(uri).timeout(timeout);
      request.headers.set('X-Venera-Pin', pin.trim());
      request.headers.contentType = ContentType.json;
      request.headers.set(HttpHeaders.acceptEncodingHeader, 'gzip');

      final bodyMap = <String, dynamic>{
        'protocolVersion': kWirelessSyncProtocolVersion,
        'mode': mode.wireValue,
        if (selectedFolders != null) 'selectedFolders': selectedFolders.toList(),
      };

      if (mode == FavoritesSyncMode.mergeTwoWay ||
          mode == FavoritesSyncMode.pushMerge) {
        final localSnapshot = store.exportSnapshot(
          deviceId: deviceId,
          deviceName: deviceName,
          folderFilter: selectedFolders,
        );
        bodyMap['snapshot'] = localSnapshot.toJson();
      }

      final plainBytes = utf8.encode(jsonEncode(bodyMap));
      List<int> wireBytes;
      if (plainBytes.length > 512) {
        wireBytes = gzip.encode(plainBytes);
        request.headers.set(HttpHeaders.contentEncodingHeader, 'gzip');
      } else {
        wireBytes = plainBytes;
      }
      request.contentLength = wireBytes.length;
      request.add(wireBytes);

      final response = await request.close().timeout(timeout);
      final (json, bytesReceived) = await _decodeJsonResponseWithSize(response);

      FavoritesSyncMergeResult? remoteResult;
      if (json['serverResult'] is Map) {
        remoteResult = FavoritesSyncMergeResult.fromJson(
          Map<String, dynamic>.from(json['serverResult'] as Map),
        );
      }

      FavoritesSyncMergeResult? localResult;
      if (mode == FavoritesSyncMode.mergeTwoWay ||
          mode == FavoritesSyncMode.pullMerge ||
          mode == FavoritesSyncMode.pullOverwrite) {
        final rawSnapshot = json['snapshot'];
        if (rawSnapshot is! Map) {
          throw const WirelessSyncException('Peer returned no favorites snapshot');
        }
        final remoteSnapshot = FavoritesSyncSnapshot.fromJson(
          Map<String, dynamic>.from(rawSnapshot),
        );
        localResult = store.applySnapshot(
          remoteSnapshot,
          overwriteFolders: mode == FavoritesSyncMode.pullOverwrite,
          folderFilter: selectedFolders,
        );
      }

      sw.stop();
      return WirelessSyncTransferReport(
        mode: mode,
        peerName: (json['deviceName'] ?? host).toString(),
        peerAddress: '$host:$port',
        localResult: localResult,
        remoteResult: remoteResult,
        bytesSent: wireBytes.length,
        bytesReceived: bytesReceived,
        duration: sw.elapsed,
        completedAt: DateTime.now(),
      );
    } on SocketException catch (e) {
      throw WirelessSyncException('Cannot connect to $host:$port (${e.message})');
    } on TimeoutException {
      throw WirelessSyncException('Sync request timed out ($host:$port)');
    } finally {
      client.close(force: true);
    }
  }

  Future<Map<String, dynamic>> _decodeJsonResponse(
    HttpClientResponse response,
  ) async {
    final (json, _) = await _decodeJsonResponseWithSize(response);
    return json;
  }

  Future<(Map<String, dynamic>, int)> _decodeJsonResponseWithSize(
    HttpClientResponse response,
  ) async {
    final builder = BytesBuilder(copy: false);
    int total = 0;
    await for (final chunk in response) {
      total += chunk.length;
      if (total > kMaxSyncBodyBytes) {
        throw const WirelessSyncException('Response payload too large');
      }
      builder.add(chunk);
    }
    final raw = builder.takeBytes();
    final isGzip = (response.headers.value(HttpHeaders.contentEncodingHeader) ??
            '')
        .toLowerCase()
        .contains('gzip');
    List<int> bytes;
    if (isGzip) {
      final decodedBuilder = BytesBuilder(copy: false);
      int decodedLen = 0;
      final stream = Stream<List<int>>.value(raw).transform(gzip.decoder);
      await for (final chunk in stream) {
        decodedLen += chunk.length;
        if (decodedLen > kMaxSyncBodyBytes) {
          throw const WirelessSyncException('Response payload too large');
        }
        decodedBuilder.add(chunk);
      }
      bytes = decodedBuilder.takeBytes();
    } else {
      bytes = raw;
    }

    Map<String, dynamic>? parsed;
    try {
      final decoded = jsonDecode(utf8.decode(bytes));
      if (decoded is Map<String, dynamic>) {
        parsed = decoded;
      }
    } catch (_) {}

    if (response.statusCode < 200 || response.statusCode >= 300) {
      final errMsg =
          parsed?['error']?.toString() ?? 'HTTP ${response.statusCode}';
      throw WirelessSyncException(errMsg, statusCode: response.statusCode);
    }
    if (parsed == null) {
      throw const WirelessSyncException('Invalid JSON response from peer');
    }
    return (parsed, raw.length);
  }
}

class WirelessFavoritesDiscovery {
  final String selfDeviceId;
  final int discoveryPort;
  final void Function(List<WirelessSyncPeer> peers) onPeersChanged;

  RawDatagramSocket? _socket;
  Timer? _probeTimer;
  Timer? _pruneTimer;
  final Map<String, WirelessSyncPeer> _peers = {};

  WirelessFavoritesDiscovery({
    required this.selfDeviceId,
    this.discoveryPort = kWirelessDiscoveryPort,
    required this.onPeersChanged,
  });

  bool get isRunning => _socket != null;
  List<WirelessSyncPeer> get peers => _sortedPeers();

  Future<void> start() async {
    if (isRunning) return;
    _socket = await _bindSocket();
    _socket!.broadcastEnabled = true;
    _socket!.listen(
      (event) {
        if (event != RawSocketEvent.read) return;
        final datagram = _socket?.receive();
        if (datagram == null) return;
        _handleDatagram(datagram);
      },
      onError: (Object e) {
        Log.warning('WirelessDiscovery', 'UDP listen error: $e');
      },
    );

    await sendProbe();
    _probeTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => sendProbe(),
    );
    _pruneTimer = Timer.periodic(
      const Duration(seconds: 3),
      (_) => _pruneStalePeers(),
    );
  }

  Future<void> stop() async {
    _probeTimer?.cancel();
    _probeTimer = null;
    _pruneTimer?.cancel();
    _pruneTimer = null;
    _socket?.close();
    _socket = null;
  }

  Future<RawDatagramSocket> _bindSocket() async {
    try {
      return await RawDatagramSocket.bind(
        InternetAddress.anyIPv4,
        discoveryPort,
        reuseAddress: true,
        reusePort: !Platform.isWindows,
      );
    } catch (_) {
      try {
        return await RawDatagramSocket.bind(
          InternetAddress.anyIPv4,
          discoveryPort,
          reuseAddress: true,
        );
      } catch (_) {
        return await RawDatagramSocket.bind(InternetAddress.anyIPv4, 0);
      }
    }
  }

  Future<void> sendProbe() async {
    final socket = _socket;
    if (socket == null) return;
    final payload = utf8.encode(
      jsonEncode({
        'magic': kWirelessDiscoveryMagic,
        'type': 'discover',
        'deviceId': selfDeviceId,
      }),
    );
    final targets = await WirelessSyncNetworkHelper.listBroadcastAddresses();
    for (final target in targets) {
      try {
        socket.send(payload, target, discoveryPort);
      } catch (_) {}
    }
  }

  void _handleDatagram(Datagram datagram) {
    try {
      final decoded = jsonDecode(utf8.decode(datagram.data));
      if (decoded is! Map<String, dynamic>) return;
      if (decoded['magic'] != kWirelessDiscoveryMagic) return;
      if (decoded['type'] != 'announce') return;
      final peerId = (decoded['deviceId'] ?? '').toString();
      if (peerId.isEmpty || peerId == selfDeviceId) return;
      final httpPort = (decoded['httpPort'] as num?)?.toInt();
      if (httpPort == null || httpPort <= 0) return;

      final peer = WirelessSyncPeer(
        deviceId: peerId,
        deviceName: (decoded['deviceName'] ?? datagram.address.address)
            .toString(),
        platform: (decoded['platform'] ?? 'unknown').toString(),
        host: datagram.address.address,
        port: httpPort,
        folderCount: (decoded['folderCount'] as num?)?.toInt() ?? 0,
        comicCount: (decoded['comicCount'] as num?)?.toInt() ?? 0,
        lastSeen: DateTime.now(),
      );
      _peers[peerId] = peer;
      onPeersChanged(_sortedPeers());
    } catch (_) {}
  }

  void _pruneStalePeers() {
    final cutoff = DateTime.now().subtract(const Duration(seconds: 10));
    final before = _peers.length;
    _peers.removeWhere((_, peer) => peer.lastSeen.isBefore(cutoff));
    if (_peers.length != before) {
      onPeersChanged(_sortedPeers());
    }
  }

  List<WirelessSyncPeer> _sortedPeers() {
    final list = _peers.values.toList();
    list.sort((a, b) => a.deviceName.compareTo(b.deviceName));
    return list;
  }
}

class WirelessFavoritesSyncService with ChangeNotifier {
  WirelessFavoritesSyncService._();

  static WirelessFavoritesSyncService? _instance;

  factory WirelessFavoritesSyncService() =>
      _instance ?? (_instance = WirelessFavoritesSyncService._());

  WirelessFavoritesSyncServer? _server;
  WirelessFavoritesDiscovery? _discovery;
  final WirelessFavoritesSyncClient _client = const WirelessFavoritesSyncClient();

  List<String> _localIps = [];
  List<WirelessSyncPeer> _discoveredPeers = [];
  final List<WirelessSyncLogEntry> _logs = [];
  WirelessSyncTransferReport? _lastReport;
  bool _isSyncing = false;
  bool _isStartingServer = false;

  bool get isServerRunning => _server?.isRunning ?? false;
  bool get isStartingServer => _isStartingServer;
  int get serverPort => _server?.port ?? kDefaultWirelessSyncPort;
  String get serverPin => _server?.pin ?? '';
  List<String> get localIps => List.unmodifiable(_localIps);
  List<WirelessSyncPeer> get discoveredPeers =>
      List.unmodifiable(_discoveredPeers);
  List<WirelessSyncLogEntry> get logs => List.unmodifiable(_logs);
  WirelessSyncTransferReport? get lastReport => _lastReport;
  bool get isSyncing => _isSyncing;
  bool get isDiscovering => _discovery?.isRunning ?? false;

  String get deviceId {
    final existing = appdata.settings['deviceId'];
    if (existing is String && existing.isNotEmpty) {
      return existing;
    }
    final generated = const Uuid().v4();
    appdata.settings['deviceId'] = generated;
    appdata.saveData(false);
    return generated;
  }

  String get deviceName {
    final saved = appdata.implicitData['wirelessSyncDeviceName'];
    if (saved is String && saved.trim().isNotEmpty) {
      return saved.trim();
    }
    return WirelessSyncNetworkHelper.defaultDeviceName();
  }

  set deviceName(String value) {
    final trimmed = value.trim();
    appdata.implicitData['wirelessSyncDeviceName'] = trimmed;
    appdata.writeImplicitData();
    notifyListeners();
  }

  String get lastPeerAddress =>
      (appdata.implicitData['wirelessSyncLastPeer'] ?? '').toString();

  set lastPeerAddress(String value) {
    appdata.implicitData['wirelessSyncLastPeer'] = value.trim();
    appdata.writeImplicitData();
  }

  void _addLog(String message, {bool isError = false}) {
    _logs.insert(
      0,
      WirelessSyncLogEntry(
        time: DateTime.now(),
        message: message,
        isError: isError,
      ),
    );
    if (_logs.length > 30) {
      _logs.removeRange(30, _logs.length);
    }
    notifyListeners();
  }

  Future<void> refreshLocalIps() async {
    _localIps = await WirelessSyncNetworkHelper.listLocalIPv4Addresses();
    notifyListeners();
  }

  Future<void> startServer({int? port}) async {
    if (isServerRunning || _isStartingServer) return;
    _isStartingServer = true;
    notifyListeners();
    try {
      await refreshLocalIps();
      final server = WirelessFavoritesSyncServer(
        store: LocalFavoritesManager(),
        deviceId: deviceId,
        deviceName: deviceName,
        preferredPort: port ?? kDefaultWirelessSyncPort,
        onActivity: (msg, {isError = false}) => _addLog(msg, isError: isError),
      );
      await server.start(port: port);
      _server = server;
    } catch (e) {
      _addLog('Failed to start sync server: $e', isError: true);
      rethrow;
    } finally {
      _isStartingServer = false;
      notifyListeners();
    }
  }

  void regeneratePin() {
    _server?.regeneratePin();
    notifyListeners();
  }

  Future<void> stopServer() async {
    final server = _server;
    _server = null;
    if (server != null) {
      await server.stop();
    }
    notifyListeners();
  }

  Future<void> startDiscovery() async {
    if (isDiscovering) {
      await _discovery?.sendProbe();
      return;
    }
    _discovery = WirelessFavoritesDiscovery(
      selfDeviceId: deviceId,
      onPeersChanged: (peers) {
        _discoveredPeers = peers;
        notifyListeners();
      },
    );
    try {
      await _discovery!.start();
    } catch (e) {
      _addLog('LAN auto-discovery unavailable: $e', isError: true);
    }
    notifyListeners();
  }

  Future<void> triggerDiscoveryProbe() async {
    if (!isDiscovering) {
      await startDiscovery();
    } else {
      await _discovery?.sendProbe();
    }
  }

  Future<void> stopDiscovery() async {
    await _discovery?.stop();
    _discovery = null;
    notifyListeners();
  }

  Future<WirelessSyncPeer> pingPeer(String host, int port) {
    return _client.ping(host, port);
  }

  Future<List<FavoritesFolderBrief>> fetchRemoteFolders({
    required String host,
    required int port,
    required String pin,
  }) {
    return _client.fetchFolders(host: host, port: port, pin: pin);
  }

  Future<WirelessSyncTransferReport> syncWithPeer({
    required String host,
    required int port,
    required String pin,
    required FavoritesSyncMode mode,
    Set<String>? selectedFolders,
  }) async {
    if (_isSyncing) {
      throw const WirelessSyncException('A sync operation is already running');
    }
    _isSyncing = true;
    notifyListeners();
    try {
      lastPeerAddress = '$host:$port';
      final report = await _client.syncWithPeer(
        store: LocalFavoritesManager(),
        deviceId: deviceId,
        deviceName: deviceName,
        host: host,
        port: port,
        pin: pin,
        mode: mode,
        selectedFolders: selectedFolders,
      );
      _lastReport = report;
      _addLog(
        'Synced with ${report.peerName} (${mode.wireValue}) in ${report.duration.inMilliseconds}ms',
      );
      return report;
    } catch (e) {
      _addLog('Sync failed ($host:$port): $e', isError: true);
      rethrow;
    } finally {
      _isSyncing = false;
      notifyListeners();
    }
  }
}

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/favorites.dart';
import 'package:venera/foundation/wireless_sync_models.dart';
import 'package:venera/utils/translations.dart';
import 'package:venera/utils/wireless_favorites_sync.dart';

void showWirelessFavoritesSync(BuildContext context) {
  showPopUpWidget(context, const WirelessFavoritesSyncView());
}

class WirelessFavoritesSyncView extends StatefulWidget {
  const WirelessFavoritesSyncView({super.key});

  @override
  State<WirelessFavoritesSyncView> createState() =>
      _WirelessFavoritesSyncViewState();
}

class _WirelessFavoritesSyncViewState extends State<WirelessFavoritesSyncView>
    with SingleTickerProviderStateMixin {
  final _service = WirelessFavoritesSyncService();
  late final TabController _tabController;

  late final TextEditingController _addressController;
  late final TextEditingController _pinController;
  late final TextEditingController _deviceNameController;
  late final TextEditingController _portController;

  FavoritesSyncMode _mode = FavoritesSyncMode.mergeTwoWay;
  bool _syncAllFolders = true;
  final Set<String> _selectedFolders = {};
  List<FavoritesFolderBrief>? _remoteFolders;
  bool _isLoadingRemoteFolders = false;

  @override
  void initState() {
    super.initState();
    _tabController = TabController(
      length: 2,
      vsync: this,
      initialIndex: _service.isServerRunning ? 1 : 0,
    );
    _addressController = TextEditingController(text: _service.lastPeerAddress);
    _pinController = TextEditingController();
    _deviceNameController = TextEditingController(text: _service.deviceName);
    _portController = TextEditingController(
      text: _service.serverPort.toString(),
    );
    _service.addListener(_onServiceChanged);
    _service.refreshLocalIps();
    _service.startDiscovery();
  }

  @override
  void dispose() {
    _service.removeListener(_onServiceChanged);
    _service.stopDiscovery();
    _tabController.dispose();
    _addressController.dispose();
    _pinController.dispose();
    _deviceNameController.dispose();
    _portController.dispose();
    super.dispose();
  }

  void _onServiceChanged() {
    if (mounted) {
      setState(() {});
    }
  }

  IconData _platformIcon(String platform) {
    return switch (platform.toLowerCase()) {
      'android' => Icons.phone_android,
      'ios' => Icons.phone_iphone,
      'windows' => Icons.desktop_windows,
      'macos' => Icons.laptop_mac,
      'linux' => Icons.computer,
      _ => Icons.devices,
    };
  }

  Set<String> _allCandidateFolders() {
    final names = <String>{};
    names.addAll(LocalFavoritesManager().folderNames);
    if (_remoteFolders != null) {
      names.addAll(_remoteFolders!.map((e) => e.name));
    }
    return names;
  }

  Future<void> _loadRemoteFolders() async {
    final parsed = WirelessSyncNetworkHelper.parseHostAndPort(
      _addressController.text,
    );
    if (parsed == null) {
      context.showMessage(message: 'Invalid host or port'.tl);
      return;
    }
    final pin = _pinController.text.trim();
    if (pin.isEmpty) {
      context.showMessage(message: 'Please enter the 6-digit pairing PIN'.tl);
      return;
    }
    setState(() {
      _isLoadingRemoteFolders = true;
    });
    try {
      final folders = await _service.fetchRemoteFolders(
        host: parsed.$1,
        port: parsed.$2,
        pin: pin,
      );
      if (!mounted) return;
      setState(() {
        _remoteFolders = folders;
        if (_selectedFolders.isEmpty) {
          _selectedFolders.addAll(_allCandidateFolders());
        }
      });
      context.showMessage(
        message: 'Connected: found @a remote folders'.tlParams({
          'a': folders.length,
        }),
      );
    } catch (e) {
      if (mounted) {
        context.showMessage(message: e.toString());
      }
    } finally {
      if (mounted) {
        setState(() {
          _isLoadingRemoteFolders = false;
        });
      }
    }
  }

  Future<void> _executeSync() async {
    final parsed = WirelessSyncNetworkHelper.parseHostAndPort(
      _addressController.text,
    );
    if (parsed == null) {
      context.showMessage(message: 'Invalid host or port'.tl);
      return;
    }
    final pin = _pinController.text.trim();
    if (pin.isEmpty) {
      context.showMessage(message: 'Please enter the 6-digit pairing PIN'.tl);
      return;
    }
    final Set<String>? folderFilter =
        _syncAllFolders ? null : Set<String>.from(_selectedFolders);
    if (folderFilter != null && folderFilter.isEmpty) {
      context.showMessage(message: 'Please select at least one folder'.tl);
      return;
    }

    if (_mode == FavoritesSyncMode.pullOverwrite) {
      bool confirmed = false;
      await showDialog<void>(
        context: context,
        builder: (ctx) => ContentDialog(
          title: 'Confirm Overwrite'.tl,
          content: Text(
            'This will overwrite matching local favorite folders with data from the remote device. Continue?'
                .tl,
          ).paddingHorizontal(16),
          actions: [
            TextButton(
              onPressed: () => Navigator.of(ctx).pop(),
              child: Text('Cancel'.tl),
            ),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: ctx.colorScheme.error,
              ),
              onPressed: () {
                confirmed = true;
                Navigator.of(ctx).pop();
              },
              child: Text('Overwrite'.tl),
            ),
          ],
        ),
      );
      if (!confirmed || !mounted) return;
    }

    try {
      final report = await _service.syncWithPeer(
        host: parsed.$1,
        port: parsed.$2,
        pin: pin,
        mode: _mode,
        selectedFolders: folderFilter,
      );
      if (!mounted) return;
      context.showMessage(
        message: 'Wireless sync completed in @ms ms'.tlParams({
          'ms': report.duration.inMilliseconds,
        }),
      );
    } catch (e) {
      if (mounted) {
        context.showMessage(message: e.toString());
      }
    }
  }

  Future<void> _toggleServer() async {
    if (_service.isServerRunning) {
      await _service.stopServer();
      return;
    }
    final customName = _deviceNameController.text.trim();
    if (customName.isNotEmpty) {
      _service.deviceName = customName;
    }
    final parsedPort = int.tryParse(_portController.text.trim());
    if (parsedPort != null && (parsedPort < 1024 || parsedPort > 65535)) {
      context.showMessage(message: 'Port must be between 1024 and 65535'.tl);
      return;
    }
    try {
      await _service.startServer(port: parsedPort);
      if (mounted) {
        _portController.text = _service.serverPort.toString();
      }
    } catch (e) {
      if (mounted) {
        context.showMessage(message: e.toString());
      }
    }
  }

  @override
  Widget build(BuildContext context) {
    return PopUpWidgetScaffold(
      title: 'Wireless Sync'.tl,
      tailing: [
        if (_service.isServerRunning)
          Container(
            margin: const EdgeInsets.only(right: 8),
            padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
            decoration: BoxDecoration(
              color: Colors.green.withAlpha(36),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Row(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Icon(Icons.circle, size: 8, color: Colors.green),
                const SizedBox(width: 4),
                Text(
                  'Hosting'.tl,
                  style: TextStyle(
                    fontSize: 12,
                    color: Colors.green.shade700,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ],
            ),
          ),
      ],
      body: Column(
        children: [
          TabBar(
            controller: _tabController,
            tabs: [
              Tab(
                icon: const Icon(Icons.sync_alt, size: 18),
                text: 'Connect & Sync'.tl,
              ),
              Tab(
                icon: const Icon(Icons.wifi_tethering, size: 18),
                text: 'Host Service'.tl,
              ),
            ],
          ),
          Expanded(
            child: TabBarView(
              controller: _tabController,
              children: [
                _buildConnectTab(context),
                _buildHostTab(context),
              ],
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildConnectTab(BuildContext context) {
    final peers = _service.discoveredPeers;
    final candidates = _allCandidateFolders().toList()..sort();
    final report = _service.lastReport;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _buildSectionHeader(
            context,
            icon: Icons.radar,
            title: 'Nearby Devices (Same Wi-Fi)'.tl,
            trailing: IconButton(
              tooltip: 'Scan Again'.tl,
              icon: const Icon(Icons.refresh, size: 20),
              onPressed: () {
                _service.triggerDiscoveryProbe();
                context.showMessage(message: 'Scanning LAN devices...'.tl);
              },
            ),
          ),
          const SizedBox(height: 6),
          Container(
            width: double.infinity,
            decoration: BoxDecoration(
              color: context.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: context.colorScheme.outlineVariant.withAlpha(120),
              ),
            ),
            child: peers.isEmpty
                ? Padding(
                    padding: const EdgeInsets.all(14),
                    child: Row(
                      children: [
                        SizedBox(
                          width: 16,
                          height: 16,
                          child: CircularProgressIndicator(
                            strokeWidth: 2,
                            color: context.colorScheme.primary,
                          ),
                        ),
                        const SizedBox(width: 12),
                        Expanded(
                          child: Text(
                            'Searching for Venera devices on the same Wi-Fi. Start "Host Service" on the other device, or enter IP:Port manually below.'
                                .tl,
                            style: TextStyle(
                              fontSize: 13,
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ),
                      ],
                    ),
                  )
                : Column(
                    children: [
                      for (var i = 0; i < peers.length; i++) ...[
                        if (i > 0) const Divider(height: 1),
                        ListTile(
                          dense: true,
                          leading: Icon(_platformIcon(peers[i].platform)),
                          title: Text(peers[i].deviceName),
                          subtitle: Text(
                            '${peers[i].address} · ${"@f folders, @c comics".tlParams({
                              "f": peers[i].folderCount,
                              "c": peers[i].comicCount,
                            })}',
                          ),
                          trailing: FilledButton.tonal(
                            onPressed: () {
                              _addressController.text = peers[i].address;
                              context.showMessage(
                                message: 'Selected @d'.tlParams({
                                  'd': peers[i].deviceName,
                                }),
                              );
                            },
                            child: Text('Select'.tl),
                          ),
                        ),
                      ],
                    ],
                  ),
          ),
          const SizedBox(height: 16),
          _buildSectionHeader(
            context,
            icon: Icons.link,
            title: 'Connection'.tl,
          ),
          const SizedBox(height: 8),
          TextField(
            controller: _addressController,
            decoration: InputDecoration(
              labelText: 'Peer Address (IP:Port)'.tl,
              hintText: '192.168.1.100:$kDefaultWirelessSyncPort',
              border: const OutlineInputBorder(),
              isDense: true,
            ),
          ),
          const SizedBox(height: 10),
          Row(
            children: [
              Expanded(
                child: TextField(
                  controller: _pinController,
                  keyboardType: TextInputType.number,
                  maxLength: 6,
                  decoration: InputDecoration(
                    labelText: 'Pairing PIN'.tl,
                    hintText: '6-digit PIN'.tl,
                    border: const OutlineInputBorder(),
                    counterText: '',
                    isDense: true,
                  ),
                ),
              ),
              const SizedBox(width: 8),
              Button.outlined(
                isLoading: _isLoadingRemoteFolders,
                onPressed: _loadRemoteFolders,
                child: Text('Check Folders'.tl),
              ),
            ],
          ),
          const SizedBox(height: 16),
          _buildSectionHeader(
            context,
            icon: Icons.tune,
            title: 'Sync Mode'.tl,
          ),
          const SizedBox(height: 6),
          _buildModeOption(
            context,
            mode: FavoritesSyncMode.mergeTwoWay,
            title: 'Two-Way Merge (Recommended)'.tl,
            subtitle:
                'Merge favorites on both devices without deleting items.'.tl,
          ),
          _buildModeOption(
            context,
            mode: FavoritesSyncMode.pullMerge,
            title: 'Pull & Merge'.tl,
            subtitle:
                'Download favorites from peer and merge into this device.'.tl,
          ),
          _buildModeOption(
            context,
            mode: FavoritesSyncMode.pushMerge,
            title: 'Push & Merge'.tl,
            subtitle:
                'Upload favorites from this device and merge into peer.'.tl,
          ),
          _buildModeOption(
            context,
            mode: FavoritesSyncMode.pullOverwrite,
            title: 'Pull & Overwrite'.tl,
            subtitle:
                'Overwrite matching local folders with peer favorites.'.tl,
          ),
          const SizedBox(height: 12),
          SwitchListTile(
            contentPadding: EdgeInsets.zero,
            title: Text('Sync All Folders'.tl),
            subtitle: Text(
              _syncAllFolders
                  ? 'All local favorite folders will be included'.tl
                  : 'Selected @a folders'.tlParams({
                      'a': _selectedFolders.length,
                    }),
            ),
            value: _syncAllFolders,
            onChanged: (v) {
              setState(() {
                _syncAllFolders = v;
                if (!v && _selectedFolders.isEmpty) {
                  _selectedFolders.addAll(candidates);
                }
              });
            },
          ),
          if (!_syncAllFolders) ...[
            if (candidates.isEmpty)
              Padding(
                padding: const EdgeInsets.only(bottom: 8),
                child: Text(
                  'No folders yet. Tap "Check Folders" to load remote folders.'
                      .tl,
                  style: TextStyle(
                    fontSize: 13,
                    color: context.colorScheme.onSurfaceVariant,
                  ),
                ),
              )
            else
              Wrap(
                spacing: 8,
                runSpacing: 6,
                children: [
                  for (final name in candidates)
                    FilterChip(
                      label: Text(name),
                      selected: _selectedFolders.contains(name),
                      onSelected: (selected) {
                        setState(() {
                          if (selected) {
                            _selectedFolders.add(name);
                          } else {
                            _selectedFolders.remove(name);
                          }
                        });
                      },
                    ),
                ],
              ),
            const SizedBox(height: 8),
          ],
          const SizedBox(height: 12),
          SizedBox(
            width: double.infinity,
            child: Button.filled(
              isLoading: _service.isSyncing,
              onPressed: _executeSync,
              child: Text('Start Wireless Sync'.tl),
            ),
          ),
          if (report != null) ...[
            const SizedBox(height: 16),
            _buildReportCard(context, report),
          ],
        ],
      ),
    );
  }

  Widget _buildModeOption(
    BuildContext context, {
    required FavoritesSyncMode mode,
    required String title,
    required String subtitle,
  }) {
    final selected = _mode == mode;
    return InkWell(
      borderRadius: BorderRadius.circular(10),
      onTap: () => setState(() => _mode = mode),
      child: Container(
        margin: const EdgeInsets.only(bottom: 6),
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(10),
          color: selected
              ? context.colorScheme.primaryContainer.withAlpha(90)
              : context.colorScheme.surfaceContainerLow,
          border: Border.all(
            color: selected
                ? context.colorScheme.primary
                : context.colorScheme.outlineVariant.withAlpha(100),
          ),
        ),
        child: Row(
          children: [
            Icon(
              selected
                  ? Icons.radio_button_checked
                  : Icons.radio_button_unchecked,
              size: 20,
              color: selected
                  ? context.colorScheme.primary
                  : context.colorScheme.onSurfaceVariant,
            ),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title,
                    style: const TextStyle(fontWeight: FontWeight.w600),
                  ),
                  Text(
                    subtitle,
                    style: TextStyle(
                      fontSize: 12,
                      color: context.colorScheme.onSurfaceVariant,
                    ),
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _buildReportCard(
    BuildContext context,
    WirelessSyncTransferReport report,
  ) {
    String formatResult(FavoritesSyncMergeResult r) {
      return '+${r.foldersCreated} ${"Folders".tl}, +${r.comicsAdded} ${"Added".tl}, ~${r.comicsUpdated} ${"Updated".tl}';
    }

    return Container(
      width: double.infinity,
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: context.colorScheme.secondaryContainer.withAlpha(90),
        borderRadius: BorderRadius.circular(12),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(
                Icons.check_circle_outline,
                size: 18,
                color: context.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Expanded(
                child: Text(
                  'Last Sync Result'.tl,
                  style: const TextStyle(fontWeight: FontWeight.w600),
                ),
              ),
              Text(
                '${report.duration.inMilliseconds} ms',
                style: TextStyle(
                  fontSize: 12,
                  color: context.colorScheme.onSurfaceVariant,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          Text('${"Peer".tl}: ${report.peerName} (${report.peerAddress})'),
          if (report.localResult != null)
            Text('${"This Device".tl}: ${formatResult(report.localResult!)}'),
          if (report.remoteResult != null)
            Text('${"Remote Device".tl}: ${formatResult(report.remoteResult!)}'),
          Text(
            '${"Traffic".tl}: ${_formatBytes(report.bytesSent)} ↑ / ${_formatBytes(report.bytesReceived)} ↓',
            style: TextStyle(
              fontSize: 12,
              color: context.colorScheme.onSurfaceVariant,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildHostTab(BuildContext context) {
    final running = _service.isServerRunning;
    final folderCount = LocalFavoritesManager().folderNames.length;
    final comicCount = LocalFavoritesManager().totalComics;
    final ips = _service.localIps;

    return SingleChildScrollView(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Container(
            width: double.infinity,
            padding: const EdgeInsets.all(14),
            decoration: BoxDecoration(
              color: running
                  ? Colors.green.withAlpha(24)
                  : context.colorScheme.surfaceContainerLow,
              borderRadius: BorderRadius.circular(12),
              border: Border.all(
                color: running
                    ? Colors.green.withAlpha(120)
                    : context.colorScheme.outlineVariant.withAlpha(120),
              ),
            ),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    Icon(
                      running ? Icons.wifi_tethering : Icons.wifi_tethering_off,
                      color: running
                          ? Colors.green.shade700
                          : context.colorScheme.onSurfaceVariant,
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Text(
                            running
                                ? 'Sync Service Running'.tl
                                : 'Sync Service Stopped'.tl,
                            style: const TextStyle(
                              fontWeight: FontWeight.w600,
                              fontSize: 15,
                            ),
                          ),
                          Text(
                            '@f folders, @c comics'.tlParams({
                              'f': folderCount,
                              'c': comicCount,
                            }),
                            style: TextStyle(
                              fontSize: 12,
                              color: context.colorScheme.onSurfaceVariant,
                            ),
                          ),
                        ],
                      ),
                    ),
                    Button.filled(
                      color: running ? context.colorScheme.error : null,
                      isLoading: _service.isStartingServer,
                      onPressed: _toggleServer,
                      child: Text(
                        running ? 'Stop Service'.tl : 'Start Service'.tl,
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
          const SizedBox(height: 14),
          if (!running) ...[
            TextField(
              controller: _deviceNameController,
              decoration: InputDecoration(
                labelText: 'Device Name'.tl,
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 10),
            TextField(
              controller: _portController,
              keyboardType: TextInputType.number,
              decoration: InputDecoration(
                labelText: 'Port'.tl,
                hintText: kDefaultWirelessSyncPort.toString(),
                border: const OutlineInputBorder(),
                isDense: true,
              ),
            ),
            const SizedBox(height: 12),
            Text(
              'Start the service to let another Venera device (or a browser on the same Wi-Fi) sync local favorites with this device.'
                  .tl,
              style: TextStyle(
                fontSize: 13,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ] else ...[
            _buildSectionHeader(
              context,
              icon: Icons.pin,
              title: 'Pairing PIN'.tl,
              trailing: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  IconButton(
                    tooltip: 'Copy'.tl,
                    icon: const Icon(Icons.copy, size: 18),
                    onPressed: () {
                      Clipboard.setData(
                        ClipboardData(text: _service.serverPin),
                      );
                      context.showMessage(message: 'Copied'.tl);
                    },
                  ),
                  IconButton(
                    tooltip: 'Refresh PIN'.tl,
                    icon: const Icon(Icons.refresh, size: 18),
                    onPressed: () {
                      _service.regeneratePin();
                      context.showMessage(message: 'Pairing PIN refreshed'.tl);
                    },
                  ),
                ],
              ),
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.symmetric(vertical: 14),
              decoration: BoxDecoration(
                color: context.colorScheme.primaryContainer.withAlpha(80),
                borderRadius: BorderRadius.circular(12),
              ),
              alignment: Alignment.center,
              child: SelectableText(
                _service.serverPin.split('').join(' '),
                style: TextStyle(
                  fontSize: 28,
                  fontWeight: FontWeight.bold,
                  letterSpacing: 4,
                  color: context.colorScheme.primary,
                ),
              ),
            ),
            const SizedBox(height: 16),
            _buildSectionHeader(
              context,
              icon: Icons.wifi,
              title: 'LAN Addresses'.tl,
              trailing: IconButton(
                tooltip: 'Refresh'.tl,
                icon: const Icon(Icons.refresh, size: 18),
                onPressed: _service.refreshLocalIps,
              ),
            ),
            const SizedBox(height: 6),
            if (ips.isEmpty)
              Text(
                'No LAN IPv4 address detected. Check Wi-Fi connection.'.tl,
                style: TextStyle(color: context.colorScheme.error),
              )
            else
              Container(
                decoration: BoxDecoration(
                  color: context.colorScheme.surfaceContainerLow,
                  borderRadius: BorderRadius.circular(12),
                  border: Border.all(
                    color: context.colorScheme.outlineVariant.withAlpha(120),
                  ),
                ),
                child: Column(
                  children: [
                    for (var i = 0; i < ips.length; i++) ...[
                      if (i > 0) const Divider(height: 1),
                      ListTile(
                        dense: true,
                        leading: const Icon(Icons.lan_outlined, size: 20),
                        title: SelectableText(
                          '${ips[i]}:${_service.serverPort}',
                        ),
                        subtitle: Text('http://${ips[i]}:${_service.serverPort}'),
                        trailing: IconButton(
                          tooltip: 'Copy'.tl,
                          icon: const Icon(Icons.copy, size: 18),
                          onPressed: () {
                            Clipboard.setData(
                              ClipboardData(
                                text: '${ips[i]}:${_service.serverPort}',
                              ),
                            );
                            context.showMessage(message: 'Copied'.tl);
                          },
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            const SizedBox(height: 8),
            Text(
              'Tip: You can also open the http:// address in any browser on the same Wi-Fi to export or import favorites.'
                  .tl,
              style: TextStyle(
                fontSize: 12,
                color: context.colorScheme.onSurfaceVariant,
              ),
            ),
          ],
          if (_service.logs.isNotEmpty) ...[
            const SizedBox(height: 16),
            _buildSectionHeader(
              context,
              icon: Icons.receipt_long,
              title: 'Activity Log'.tl,
            ),
            const SizedBox(height: 6),
            Container(
              width: double.infinity,
              padding: const EdgeInsets.all(10),
              decoration: BoxDecoration(
                color: context.colorScheme.surfaceContainerLow,
                borderRadius: BorderRadius.circular(10),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final entry in _service.logs.take(10))
                    Padding(
                      padding: const EdgeInsets.symmetric(vertical: 2),
                      child: Text(
                        '[${_formatTime(entry.time)}] ${entry.message}',
                        style: TextStyle(
                          fontSize: 12,
                          color: entry.isError
                              ? context.colorScheme.error
                              : context.colorScheme.onSurfaceVariant,
                        ),
                      ),
                    ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }

  Widget _buildSectionHeader(
    BuildContext context, {
    required IconData icon,
    required String title,
    Widget? trailing,
  }) {
    return Row(
      children: [
        Icon(icon, size: 18, color: context.colorScheme.primary),
        const SizedBox(width: 6),
        Expanded(
          child: Text(
            title,
            style: const TextStyle(fontWeight: FontWeight.w600, fontSize: 14),
          ),
        ),
        if (trailing != null) trailing,
      ],
    );
  }

  String _formatTime(DateTime t) {
    final h = t.hour.toString().padLeft(2, '0');
    final m = t.minute.toString().padLeft(2, '0');
    final s = t.second.toString().padLeft(2, '0');
    return '$h:$m:$s';
  }

  String _formatBytes(int bytes) {
    if (bytes < 1024) return '$bytes B';
    if (bytes < 1024 * 1024) return '${(bytes / 1024).toStringAsFixed(1)} KB';
    return '${(bytes / (1024 * 1024)).toStringAsFixed(2)} MB';
  }
}

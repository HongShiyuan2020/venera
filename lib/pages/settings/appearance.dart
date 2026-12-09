part of 'settings_page.dart';

class AppearanceSettings extends StatefulWidget {
  const AppearanceSettings({super.key});

  @override
  State<AppearanceSettings> createState() => _AppearanceSettingsState();
}

class _AppearanceSettingsState extends State<AppearanceSettings> {
  String _keyBindingSubtitle() {
    final prev = EInk.prevKeyCode;
    final next = EInk.nextKeyCode;
    if (prev <= 0 && next <= 0) {
      return "Default: Volume / PageUp & PageDown keys".tl;
    }
    return "${"Prev Page".tl}: ${prev > 0 ? 'KeyCode $prev' : 'Default'.tl} · "
        "${"Next Page".tl}: ${next > 0 ? 'KeyCode $next' : 'Default'.tl}";
  }

  void _openKeyBindingDialog() {
    showDialog(
      context: App.rootContext,
      builder: (context) => _EInkKeyBindingDialog(
        onSaved: () {
          PageTurnKeyManager.instance.syncNativeConfig();
          if (mounted) setState(() {});
        },
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final isEInk = EInk.enabled;
    return SmoothCustomScrollView(
      slivers: [
        SliverAppbar(title: Text("Appearance".tl)),
        SelectSetting(
          title: "Theme Mode".tl,
          settingKey: "theme_mode",
          optionTranslation: {
            "system": "System".tl,
            "light": "Light".tl,
            "dark": "Dark".tl,
          },
          onChanged: () async {
            App.forceRebuild();
          },
        ).toSliver(),
        SelectSetting(
          title: "Theme Color".tl,
          settingKey: "color",
          optionTranslation: {
            "system": "System".tl,
            "red": "Red".tl,
            "pink": "Pink".tl,
            "purple": "Purple".tl,
            "green": "Green".tl,
            "orange": "Orange".tl,
            "blue": "Blue".tl,
          },
          onChanged: () async {
            await App.init();
            App.forceRebuild();
          },
        ).toSliver(),
        const Divider().toSliver(),
        _SwitchSetting(
          title: "E-Ink Mode".tl,
          subtitle:
              "Optimize display, disable animations, and use button paging for E-Ink screens"
                  .tl,
          settingKey: "enableEInkMode",
          onChanged: () {
            PageTurnKeyManager.instance.syncNativeConfig();
            App.forceRebuild();
            if (mounted) setState(() {});
          },
        ).toSliver(),
        if (isEInk) ...[
          _SwitchSetting(
            title: "High Contrast Monochrome Theme".tl,
            subtitle:
                "Pure white background, crisp borders, and high-contrast text"
                    .tl,
            settingKey: "eInkHighContrastTheme",
            onChanged: () {
              App.forceRebuild();
            },
          ).toSliver(),
          _SwitchSetting(
            title: "Reverse Physical Page Keys".tl,
            subtitle:
                "Swap previous and next actions of physical page-turn buttons"
                    .tl,
            settingKey: "reverseEInkPhysicalKeys",
          ).toSliver(),
          if (App.isAndroid)
            _CallbackSetting(
              title: "Custom Physical Page Keys".tl,
              subtitle: _keyBindingSubtitle(),
              actionTitle: "Configure".tl,
              callback: _openKeyBindingDialog,
            ).toSliver(),
        ],
      ],
    );
  }
}

class _EInkKeyBindingDialog extends StatefulWidget {
  const _EInkKeyBindingDialog({required this.onSaved});

  final VoidCallback onSaved;

  @override
  State<_EInkKeyBindingDialog> createState() => _EInkKeyBindingDialogState();
}

class _EInkKeyBindingDialogState extends State<_EInkKeyBindingDialog> {
  StreamSubscription<CapturedPhysicalKey>? _sub;
  int _step = 0; // 0 = waiting for prev key, 1 = waiting for next key, 2 = done
  int _prevCode = 0;
  int _nextCode = 0;
  String? _prevName;
  String? _nextName;

  @override
  void initState() {
    super.initState();
    _prevCode = EInk.prevKeyCode;
    _nextCode = EInk.nextKeyCode;
    _sub = PageTurnKeyManager.instance.capturePhysicalKeys().listen(_onKey);
  }

  void _onKey(CapturedPhysicalKey key) {
    if (!mounted || key.keyCode <= 0) return;
    setState(() {
      if (_step == 0) {
        _prevCode = key.keyCode;
        _prevName = key.keyName;
        _step = 1;
      } else if (_step == 1) {
        _nextCode = key.keyCode;
        _nextName = key.keyName;
        _step = 2;
      }
    });
  }

  @override
  void dispose() {
    _sub?.cancel();
    super.dispose();
  }

  void _resetDefault() {
    appdata.settings['eInkPrevKeyCode'] = 0;
    appdata.settings['eInkNextKeyCode'] = 0;
    appdata.saveData();
    widget.onSaved();
    Navigator.of(context).pop();
  }

  void _save() {
    appdata.settings['eInkPrevKeyCode'] = _prevCode;
    appdata.settings['eInkNextKeyCode'] = _nextCode;
    appdata.saveData();
    widget.onSaved();
    Navigator.of(context).pop();
  }

  @override
  Widget build(BuildContext context) {
    final prompt = switch (_step) {
      0 => "Press the physical button for Previous Page".tl,
      1 => "Press the physical button for Next Page".tl,
      _ => "Physical page keys captured. Tap Confirm to save.".tl,
    };

    return ContentDialog(
      title: "Custom Physical Page Keys".tl,
      content: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          mainAxisSize: MainAxisSize.min,
          children: [
            Text(prompt, style: ts.s16.bold),
            const SizedBox(height: 12),
            Text(
              "${"Prev Page".tl}: ${_prevCode > 0 ? '${_prevName ?? 'KeyCode'} ($_prevCode)' : 'Default'.tl}",
            ),
            const SizedBox(height: 6),
            Text(
              "${"Next Page".tl}: ${_nextCode > 0 ? '${_nextName ?? 'KeyCode'} ($_nextCode)' : 'Default'.tl}",
            ),
            const SizedBox(height: 8),
            Text(
              "Default: Volume / PageUp & PageDown keys".tl,
              style: ts.s12,
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: _resetDefault,
          child: Text("Reset".tl),
        ),
        if (_step == 2)
          TextButton(
            onPressed: () {
              setState(() {
                _step = 0;
              });
            },
            child: Text("Retry".tl),
          ),
        FilledButton(
          onPressed: _step == 2 ? _save : null,
          child: Text("Confirm".tl),
        ),
      ],
    );
  }
}

import 'dart:async';
import 'dart:math' as math;

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/log.dart';

/// Central configuration and helpers for E-Ink display adaptation.
abstract final class EInk {
  static bool get enabled => appdata.settings['enableEInkMode'] == true;

  static bool get highContrast =>
      enabled && appdata.settings['eInkHighContrastTheme'] == true;

  static bool get reversePhysicalKeys =>
      enabled && appdata.settings['reverseEInkPhysicalKeys'] == true;

  static int get prevKeyCode =>
      (appdata.settings['eInkPrevKeyCode'] as num?)?.toInt() ?? 0;

  static int get nextKeyCode =>
      (appdata.settings['eInkNextKeyCode'] as num?)?.toInt() ?? 0;

  static Duration animationDuration(Duration normal) =>
      enabled ? Duration.zero : normal;
}

/// Pure layout & pagination calculations for non-scrolling E-Ink grids.
class EInkGridMetrics {
  const EInkGridMetrics({
    required this.crossAxisCount,
    required this.rowCount,
    required this.itemWidth,
    required this.itemHeight,
  });

  final int crossAxisCount;
  final int rowCount;
  final double itemWidth;
  final double itemHeight;

  int get itemsPerPage => math.max(1, crossAxisCount * rowCount);

  /// Matches [SliverGridDelegateWithComics] sizing so tiles look consistent
  /// while fitting an integer number of rows into [height] with zero scrolling.
  factory EInkGridMetrics.forComicGrid({
    required double width,
    required double height,
    required bool briefMode,
    required double scale,
  }) {
    final safeWidth = math.max(1.0, width);
    final safeHeight = math.max(1.0, height);
    final safeScale = scale.clamp(0.5, 1.5);

    int crossAxisCount;
    double itemHeight;
    if (briefMode) {
      final maxCrossAxisExtent = 192.0 * safeScale;
      const childAspectRatio = 0.64;
      crossAxisCount = math.max(1, (safeWidth / maxCrossAxisExtent).ceil());
      final itemWidth = safeWidth / crossAxisCount;
      itemHeight = itemWidth / childAspectRatio;
    } else {
      const minCrossAxisExtent = 360.0;
      crossAxisCount = math.max(1, safeWidth ~/ minCrossAxisExtent);
      itemHeight = 152.0 * safeScale;
    }

    final itemWidth = safeWidth / crossAxisCount;
    final rowCount = math.max(1, (safeHeight / itemHeight).floor());
    final clampedHeight = math.min(itemHeight, safeHeight / rowCount);

    return EInkGridMetrics(
      crossAxisCount: crossAxisCount,
      rowCount: rowCount,
      itemWidth: itemWidth,
      itemHeight: clampedHeight,
    );
  }

  /// Matches [SliverGridDelegateWithFixedHeight] sizing (used by chapter grids).
  factory EInkGridMetrics.forFixedHeightGrid({
    required double width,
    required double height,
    required double maxCrossAxisExtent,
    required double itemHeight,
  }) {
    final safeWidth = math.max(1.0, width);
    final safeHeight = math.max(1.0, height);
    var crossItems = safeWidth ~/ maxCrossAxisExtent;
    if (safeWidth % maxCrossAxisExtent != 0) {
      crossItems += 1;
    }
    crossItems = math.max(1, crossItems);
    final rowCount = math.max(1, (safeHeight / itemHeight).floor());
    final clampedHeight = math.min(itemHeight, safeHeight / rowCount);

    return EInkGridMetrics(
      crossAxisCount: crossItems,
      rowCount: rowCount,
      itemWidth: safeWidth / crossItems,
      itemHeight: clampedHeight,
    );
  }

  static int pageCount(int totalItems, int itemsPerPage) {
    if (totalItems <= 0) return 1;
    final perPage = math.max(1, itemsPerPage);
    return (totalItems / perPage).ceil();
  }

  static int clampPage(int page, int totalItems, int itemsPerPage) {
    final totalPages = pageCount(totalItems, itemsPerPage);
    return page.clamp(0, totalPages - 1);
  }

  static (int start, int end) sliceRange(
    int page,
    int totalItems,
    int itemsPerPage,
  ) {
    if (totalItems <= 0) return (0, 0);
    final perPage = math.max(1, itemsPerPage);
    final clamped = clampPage(page, totalItems, perPage);
    final start = clamped * perPage;
    final end = math.min(start + perPage, totalItems);
    return (start, end);
  }
}

class PageTurnHandler {
  PageTurnHandler({
    required this.onPrev,
    required this.onNext,
    required this.isActive,
    this.priority = 50,
    this.isReader = false,
    this.allowReverse = true,
  });

  final VoidCallback onPrev;
  final VoidCallback onNext;
  final bool Function() isActive;

  /// Higher priority handlers win when multiple handlers report active.
  /// Typical values: Reader = 100, Modal/SideBar/Dialog = 80, Normal page = 50.
  final int priority;

  /// Marks the reader handler so keyboard arrow keys handled by the reader
  /// itself are not double-dispatched by the fallback keyboard listener.
  final bool isReader;

  /// Whether [EInk.reversePhysicalKeys] should invert this handler's direction.
  final bool allowReverse;
}

class CapturedPhysicalKey {
  const CapturedPhysicalKey({required this.keyCode, required this.keyName});

  final int keyCode;
  final String keyName;
}

/// Centralized, route-aware router for physical page-turn keys (iReader Ocean
/// 6 Pro side buttons, volume keys, PageUp/PageDown, and custom bound keys).
class PageTurnKeyManager {
  PageTurnKeyManager._();

  static final PageTurnKeyManager instance = PageTurnKeyManager._();

  static const _volumeEventChannel = EventChannel('venera/volume');
  static const _keyCaptureChannel = EventChannel('venera/key_capture');
  static const _methodChannel = MethodChannel('venera/method_channel');

  final List<PageTurnHandler> _handlers = [];
  StreamSubscription<dynamic>? _nativeSubscription;
  bool _keyboardHookInstalled = false;

  void register(PageTurnHandler handler) {
    if (!_handlers.contains(handler)) {
      _handlers.add(handler);
      _updateSubscriptions();
    }
  }

  void unregister(PageTurnHandler handler) {
    if (_handlers.remove(handler)) {
      _updateSubscriptions();
    }
  }

  /// Syncs custom physical key configuration to Android MainActivity.
  Future<void> syncNativeConfig() async {
    if (!App.isAndroid) return;
    try {
      await _methodChannel.invokeMethod('setEInkKeyConfig', {
        'enabled': EInk.enabled,
        'prevKeyCode': EInk.prevKeyCode,
        'nextKeyCode': EInk.nextKeyCode,
      });
    } catch (e) {
      Log.error('EInk', 'Failed to sync native key config: $e');
    }
  }

  /// Captures raw Android physical key presses for the key-binding dialog.
  Stream<CapturedPhysicalKey> capturePhysicalKeys() {
    if (!App.isAndroid) {
      return const Stream.empty();
    }
    return _keyCaptureChannel.receiveBroadcastStream().map((event) {
      if (event is Map) {
        final code = (event['keyCode'] as num?)?.toInt() ?? 0;
        final name = event['keyName']?.toString() ?? 'KEYCODE_$code';
        return CapturedPhysicalKey(keyCode: code, keyName: name);
      }
      return const CapturedPhysicalKey(keyCode: 0, keyName: 'UNKNOWN');
    });
  }

  void _updateSubscriptions() {
    if (_handlers.isNotEmpty) {
      if (App.isAndroid && _nativeSubscription == null) {
        _nativeSubscription = _volumeEventChannel
            .receiveBroadcastStream()
            .listen(_onNativeKeyEvent, onError: (_) {});
      }
      if (!_keyboardHookInstalled) {
        HardwareKeyboard.instance.addHandler(_onHardwareKeyEvent);
        _keyboardHookInstalled = true;
      }
    } else {
      _nativeSubscription?.cancel();
      _nativeSubscription = null;
      if (_keyboardHookInstalled) {
        HardwareKeyboard.instance.removeHandler(_onHardwareKeyEvent);
        _keyboardHookInstalled = false;
      }
    }
  }

  void _onNativeKeyEvent(dynamic event) {
    if (event == 1) {
      dispatch(isNext: false);
    } else if (event == 2) {
      dispatch(isNext: true);
    }
  }

  bool _isTextInputFocused() {
    final focus = FocusManager.instance.primaryFocus;
    final ctx = focus?.context;
    if (ctx == null) return false;
    return ctx.widget is EditableText ||
        ctx.findAncestorWidgetOfExactType<EditableText>() != null;
  }

  bool _onHardwareKeyEvent(KeyEvent event) {
    if (event is! KeyDownEvent) return false;
    final key = event.logicalKey;

    bool? isNext;
    if (key == LogicalKeyboardKey.pageUp) {
      isNext = false;
    } else if (key == LogicalKeyboardKey.pageDown) {
      isNext = true;
    } else if (EInk.enabled && !_isTextInputFocused()) {
      final top = _findActiveHandler();
      // Do not intercept arrow keys while inside the Reader, which manages
      // directional arrow keys according to reading direction itself.
      if (top != null && !top.isReader) {
        if (key == LogicalKeyboardKey.arrowUp) {
          isNext = false;
        } else if (key == LogicalKeyboardKey.arrowDown) {
          isNext = true;
        }
      }
    }

    if (isNext == null) return false;
    return dispatch(isNext: isNext);
  }

  PageTurnHandler? _findActiveHandler() {
    PageTurnHandler? winner;
    for (var i = _handlers.length - 1; i >= 0; i--) {
      final handler = _handlers[i];
      bool active = false;
      try {
        active = handler.isActive();
      } catch (_) {
        active = false;
      }
      if (!active) continue;
      if (winner == null || handler.priority > winner.priority) {
        winner = handler;
      }
    }
    return winner;
  }

  /// Dispatches a page-turn action to the highest-priority active handler.
  /// Returns true if a handler handled the event.
  bool dispatch({required bool isNext, bool? reverseOverride}) {
    final handler = _findActiveHandler();
    if (handler == null) return false;
    final shouldReverse =
        reverseOverride ?? (handler.allowReverse && EInk.reversePhysicalKeys);
    final effectiveNext = shouldReverse ? !isNext : isNext;
    if (effectiveNext) {
      handler.onNext();
    } else {
      handler.onPrev();
    }
    return true;
  }

  /// Returns true when [context] belongs to the top-most route and is visibly
  /// painted within the current screen bounds (handles TabBarView kept-alive
  /// offscreen tabs and dual-navigator coverage).
  static bool isContextVisibleOnScreen(
    BuildContext context, {
    bool isRootRoute = false,
  }) {
    if (!context.mounted) return false;
    final route = ModalRoute.of(context);
    if (route != null && !route.isCurrent) return false;
    if (!isRootRoute) {
      final rootState = App.rootNavigatorKey.currentState;
      if (rootState != null && rootState.canPop()) {
        return false;
      }
    }
    final renderObject = context.findRenderObject();
    if (renderObject is! RenderBox ||
        !renderObject.attached ||
        !renderObject.hasSize) {
      return false;
    }
    if (renderObject.size.isEmpty) return false;
    final topLeft = renderObject.localToGlobal(Offset.zero);
    final rect = topLeft & renderObject.size;
    final screenSize = MediaQuery.sizeOf(context);
    final intersection = rect.intersect(Offset.zero & screenSize);
    return intersection.width > 10 && intersection.height > 10;
  }
}

/// Declarative widget that binds physical page-turn keys while mounted & visible.
class EInkPageTurnScope extends StatefulWidget {
  const EInkPageTurnScope({
    super.key,
    required this.onPrev,
    required this.onNext,
    required this.child,
    this.enabled = true,
    this.priority = 50,
    this.isRootRoute = false,
    this.isReader = false,
    this.isActive,
  });

  final VoidCallback onPrev;
  final VoidCallback onNext;
  final Widget child;
  final bool enabled;
  final int priority;
  final bool isRootRoute;
  final bool isReader;
  final bool Function()? isActive;

  @override
  State<EInkPageTurnScope> createState() => _EInkPageTurnScopeState();
}

class _EInkPageTurnScopeState extends State<EInkPageTurnScope> {
  PageTurnHandler? _handler;

  void _syncRegistration() {
    if (widget.enabled) {
      if (_handler == null) {
        _handler = PageTurnHandler(
          onPrev: () => widget.onPrev(),
          onNext: () => widget.onNext(),
          priority: widget.priority,
          isReader: widget.isReader,
          isActive: () {
            if (!mounted) return false;
            if (widget.isActive != null && !widget.isActive!()) {
              return false;
            }
            return PageTurnKeyManager.isContextVisibleOnScreen(
              context,
              isRootRoute: widget.isRootRoute,
            );
          },
        );
        PageTurnKeyManager.instance.register(_handler!);
      }
    } else if (_handler != null) {
      PageTurnKeyManager.instance.unregister(_handler!);
      _handler = null;
    }
  }

  @override
  void initState() {
    super.initState();
    _syncRegistration();
  }

  @override
  void didUpdateWidget(covariant EInkPageTurnScope oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.enabled != widget.enabled ||
        oldWidget.priority != widget.priority ||
        oldWidget.isReader != widget.isReader) {
      if (_handler != null) {
        PageTurnKeyManager.instance.unregister(_handler!);
        _handler = null;
      }
      _syncRegistration();
    }
  }

  @override
  void dispose() {
    if (_handler != null) {
      PageTurnKeyManager.instance.unregister(_handler!);
      _handler = null;
    }
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return widget.child;
  }
}

/// Zero-animation page transitions builder for E-Ink displays.
class EInkNoTransitionsBuilder extends PageTransitionsBuilder {
  const EInkNoTransitionsBuilder();

  @override
  Widget buildTransitions<T>(
    PageRoute<T> route,
    BuildContext context,
    Animation<double> animation,
    Animation<double> secondaryAnimation,
    Widget child,
  ) {
    return child;
  }
}

/// ScrollBehavior for E-Ink displays: no stretch/glow overscroll, no bouncing.
class EInkScrollBehavior extends MaterialScrollBehavior {
  const EInkScrollBehavior();

  @override
  ScrollPhysics getScrollPhysics(BuildContext context) {
    return const ClampingScrollPhysics();
  }

  @override
  Widget buildOverscrollIndicator(
    BuildContext context,
    Widget child,
    ScrollableDetails details,
  ) {
    return child;
  }
}

/// Builds high-contrast, zero-animation ThemeData tailored for E-Ink panels.
abstract final class EInkTheme {
  static const PageTransitionsTheme noTransitionsTheme = PageTransitionsTheme(
    builders: {
      TargetPlatform.android: EInkNoTransitionsBuilder(),
      TargetPlatform.iOS: EInkNoTransitionsBuilder(),
      TargetPlatform.linux: EInkNoTransitionsBuilder(),
      TargetPlatform.macOS: EInkNoTransitionsBuilder(),
      TargetPlatform.windows: EInkNoTransitionsBuilder(),
      TargetPlatform.fuchsia: EInkNoTransitionsBuilder(),
    },
  );

  static ThemeData applyTo(ThemeData base, Brightness brightness) {
    final isDark = brightness == Brightness.dark;
    if (!EInk.highContrast) {
      return base.copyWith(
        splashFactory: NoSplash.splashFactory,
        highlightColor: Colors.transparent,
        splashColor: Colors.transparent,
        hoverColor: Colors.transparent,
        pageTransitionsTheme: noTransitionsTheme,
      );
    }

    final Color bg = isDark ? const Color(0xFF000000) : const Color(0xFFFFFFFF);
    final Color fg = isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final Color containerLow =
        isDark ? const Color(0xFF141414) : const Color(0xFFF4F4F4);
    final Color container =
        isDark ? const Color(0xFF1F1F1F) : const Color(0xFFEBEBEB);
    final Color containerHigh =
        isDark ? const Color(0xFF2B2B2B) : const Color(0xFFE0E0E0);
    final Color outline =
        isDark ? const Color(0xFFFFFFFF) : const Color(0xFF000000);
    final Color outlineVariant =
        isDark ? const Color(0xFFB0B0B0) : const Color(0xFF555555);
    final Color mutedText =
        isDark ? const Color(0xFFD0D0D0) : const Color(0xFF333333);

    final colorScheme = ColorScheme(
      brightness: brightness,
      primary: fg,
      onPrimary: bg,
      primaryContainer: containerHigh,
      onPrimaryContainer: fg,
      secondary: fg,
      onSecondary: bg,
      secondaryContainer: container,
      onSecondaryContainer: fg,
      tertiary: fg,
      onTertiary: bg,
      tertiaryContainer: container,
      onTertiaryContainer: fg,
      error: fg,
      onError: bg,
      errorContainer: containerHigh,
      onErrorContainer: fg,
      surface: bg,
      onSurface: fg,
      surfaceDim: containerLow,
      surfaceBright: bg,
      surfaceContainerLowest: bg,
      surfaceContainerLow: containerLow,
      surfaceContainer: container,
      surfaceContainerHigh: containerHigh,
      surfaceContainerHighest: containerHigh,
      onSurfaceVariant: mutedText,
      outline: outline,
      outlineVariant: outlineVariant,
      shadow: Colors.transparent,
      scrim: isDark ? Colors.black87 : Colors.black54,
      inverseSurface: fg,
      onInverseSurface: bg,
      inversePrimary: bg,
      surfaceTint: Colors.transparent,
    );

    return ThemeData(
      useMaterial3: true,
      brightness: brightness,
      colorScheme: colorScheme,
      scaffoldBackgroundColor: bg,
      canvasColor: bg,
      cardColor: bg,
      fontFamily: base.textTheme.bodyMedium?.fontFamily,
      splashFactory: NoSplash.splashFactory,
      highlightColor: Colors.transparent,
      splashColor: Colors.transparent,
      hoverColor: Colors.transparent,
      pageTransitionsTheme: noTransitionsTheme,
      dividerTheme: DividerThemeData(
        color: outlineVariant,
        thickness: 1.0,
        space: 1.0,
      ),
      iconTheme: IconThemeData(color: fg),
      appBarTheme: AppBarTheme(
        backgroundColor: bg,
        foregroundColor: fg,
        elevation: 0,
        scrolledUnderElevation: 0,
        surfaceTintColor: Colors.transparent,
      ),
      dialogTheme: DialogThemeData(
        backgroundColor: bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(12),
          side: BorderSide(color: outline, width: 1.5),
        ),
      ),
      filledButtonTheme: FilledButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          backgroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return containerLow;
            }
            return fg;
          }),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return outlineVariant;
            }
            return bg;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: outlineVariant, width: 1.0);
            }
            return BorderSide(color: outline, width: 1.2);
          }),
          animationDuration: Duration.zero,
        ),
      ),
      outlinedButtonTheme: OutlinedButtonThemeData(
        style: ButtonStyle(
          elevation: const WidgetStatePropertyAll(0),
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return outlineVariant;
            }
            return fg;
          }),
          side: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return BorderSide(color: outlineVariant, width: 1.0);
            }
            return BorderSide(color: outline, width: 1.2);
          }),
          animationDuration: Duration.zero,
        ),
      ),
      textButtonTheme: TextButtonThemeData(
        style: ButtonStyle(
          foregroundColor: WidgetStateProperty.resolveWith((states) {
            if (states.contains(WidgetState.disabled)) {
              return outlineVariant;
            }
            return fg;
          }),
          animationDuration: Duration.zero,
        ),
      ),
      switchTheme: SwitchThemeData(
        thumbColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? bg : fg;
        }),
        trackColor: WidgetStateProperty.resolveWith((states) {
          return states.contains(WidgetState.selected) ? fg : bg;
        }),
        trackOutlineColor: WidgetStatePropertyAll(outline),
        trackOutlineWidth: const WidgetStatePropertyAll(1.5),
      ),
      floatingActionButtonTheme: FloatingActionButtonThemeData(
        elevation: 0,
        highlightElevation: 0,
        backgroundColor: bg,
        foregroundColor: fg,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(14),
          side: BorderSide(color: outline, width: 1.5),
        ),
      ),
      progressIndicatorTheme: ProgressIndicatorThemeData(
        color: fg,
        linearTrackColor: containerHigh,
        circularTrackColor: containerHigh,
      ),
      popupMenuTheme: PopupMenuThemeData(
        color: bg,
        elevation: 0,
        surfaceTintColor: Colors.transparent,
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(8),
          side: BorderSide(color: outline, width: 1.2),
        ),
      ),
    );
  }
}

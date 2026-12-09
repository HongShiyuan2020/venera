part of 'components.dart';

/// Fixed bottom pagination bar tailored for E-Ink displays.
class EInkPageBar extends StatelessWidget {
  const EInkPageBar({
    super.key,
    required this.pageLabel,
    required this.canPrev,
    required this.canNext,
    required this.onPrev,
    required this.onNext,
    this.onTapPage,
    this.includeBottomPadding = true,
    this.compact = false,
  });

  final String pageLabel;
  final bool canPrev;
  final bool canNext;
  final VoidCallback onPrev;
  final VoidCallback onNext;
  final VoidCallback? onTapPage;
  final bool includeBottomPadding;
  final bool compact;

  @override
  Widget build(BuildContext context) {
    final cs = context.colorScheme;
    final bottomPadding =
        includeBottomPadding ? MediaQuery.of(context).padding.bottom : 0.0;
    final buttonHeight = compact ? 36.0 : 40.0;
    final buttonWidth = compact ? 88.0 : 104.0;

    return Container(
      decoration: BoxDecoration(
        color: cs.surface,
        border: Border(
          top: BorderSide(color: cs.outline, width: 1.0),
        ),
      ),
      padding: EdgeInsets.fromLTRB(12, 8, 12, 8 + bottomPadding),
      child: Row(
        children: [
          SizedBox(
            width: buttonWidth,
            height: buttonHeight,
            child: OutlinedButton(
              onPressed: canPrev ? onPrev : null,
              style: OutlinedButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                "Prev Page".tl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
          Expanded(
            child: Center(
              child: InkWell(
                borderRadius: BorderRadius.circular(8),
                onTap: onTapPage,
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 7,
                  ),
                  decoration: BoxDecoration(
                    color: cs.surfaceContainerLow,
                    borderRadius: BorderRadius.circular(8),
                    border: Border.all(
                      color: onTapPage != null ? cs.outline : cs.outlineVariant,
                      width: 1.0,
                    ),
                  ),
                  child: Text(
                    pageLabel,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 14,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                ),
              ),
            ),
          ),
          SizedBox(
            width: buttonWidth,
            height: buttonHeight,
            child: FilledButton(
              onPressed: canNext ? onNext : null,
              style: FilledButton.styleFrom(
                padding: const EdgeInsets.symmetric(horizontal: 8),
                shape: RoundedRectangleBorder(
                  borderRadius: BorderRadius.circular(8),
                ),
              ),
              child: Text(
                "Next Page".tl,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ),
          ),
        ],
      ),
    );
  }
}

void showEInkJumpPageDialog({
  required BuildContext context,
  required int currentPage,
  int? maxPage,
  required void Function(int page) onJump,
}) {
  final controller = TextEditingController(text: currentPage.toString());

  void submit(BuildContext dialogContext) {
    final page = int.tryParse(controller.text.trim());
    Navigator.of(dialogContext).pop();
    if (page == null || page < 1 || (maxPage != null && page > maxPage)) {
      App.rootContext.showMessage(message: "Invalid page".tl);
      return;
    }
    onJump(page);
  }

  showDialog(
    context: App.rootContext,
    builder: (dialogContext) {
      return ContentDialog(
        title: "Jump to page".tl,
        content: TextField(
          controller: controller,
          autofocus: true,
          keyboardType: TextInputType.number,
          decoration: InputDecoration(
            labelText: maxPage != null ? "${"Page".tl} (1-$maxPage)" : "Page".tl,
          ),
          inputFormatters: <TextInputFormatter>[
            FilteringTextInputFormatter.digitsOnly,
          ],
          onSubmitted: (_) => submit(dialogContext),
        ).paddingHorizontal(16),
        actions: [
          Button.filled(
            onPressed: () => submit(dialogContext),
            child: Text("Jump".tl),
          ),
        ],
      );
    },
  );
}

/// Non-scrolling, button-paged grid for in-memory comic lists in E-Ink mode.
class EInkPagedGridComics extends StatefulWidget {
  const EInkPagedGridComics({
    super.key,
    required this.comics,
    this.header,
    this.selections,
    this.badgeBuilder,
    this.menuBuilder,
    this.onTap,
    this.onLongPressed,
    this.emptyWidget,
    this.priority = 50,
    this.isRootRoute = false,
    this.includeBottomPadding = true,
  });

  final List<Comic> comics;
  final Widget? header;
  final Map<Comic, bool>? selections;
  final String? Function(Comic)? badgeBuilder;
  final List<MenuEntry> Function(Comic)? menuBuilder;
  final void Function(Comic, int heroID)? onTap;
  final void Function(Comic, int heroID)? onLongPressed;
  final Widget? emptyWidget;
  final int priority;
  final bool isRootRoute;
  final bool includeBottomPadding;

  @override
  State<EInkPagedGridComics> createState() => _EInkPagedGridComicsState();
}

class _EInkPagedGridComicsState extends State<EInkPagedGridComics> {
  int _page = 0;
  int _itemsPerPage = 1;
  List<Comic> _visibleComics = const [];
  final ScrollController _scrollController =
      ScrollController(keepScrollOffset: false);

  void _refreshVisibleComics() {
    _visibleComics = widget.comics.where((c) => isBlocked(c) == null).toList();
    _page = EInkGridMetrics.clampPage(_page, _visibleComics.length, _itemsPerPage);
  }

  void _onSettingsOrHistoryChanged() {
    if (!mounted) return;
    setState(_refreshVisibleComics);
  }

  @override
  void initState() {
    super.initState();
    _refreshVisibleComics();
    appdata.settings.addListener(_onSettingsOrHistoryChanged);
  }

  @override
  void didUpdateWidget(covariant EInkPagedGridComics oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (!oldWidget.comics.isEqualTo(widget.comics)) {
      _refreshVisibleComics();
    }
  }

  @override
  void dispose() {
    _scrollController.dispose();
    appdata.settings.removeListener(_onSettingsOrHistoryChanged);
    super.dispose();
  }

  int get _totalPages =>
      EInkGridMetrics.pageCount(_visibleComics.length, _itemsPerPage);

  void _prevPage() {
    if (_page > 0) {
      setState(() {
        _page--;
      });
    }
  }

  void _nextPage() {
    if (_page + 1 < _totalPages) {
      setState(() {
        _page++;
      });
    }
  }

  void _jumpToPage(int oneBasedPage) {
    setState(() {
      _page = EInkGridMetrics.clampPage(
        oneBasedPage - 1,
        _visibleComics.length,
        _itemsPerPage,
      );
    });
  }

  @override
  Widget build(BuildContext context) {
    final briefMode = appdata.settings['comicDisplayMode'] == 'brief';
    final scale = (appdata.settings['comicTileScale'] as num).toDouble();

    return EInkPageTurnScope(
      priority: widget.priority,
      isRootRoute: widget.isRootRoute,
      onPrev: _prevPage,
      onNext: _nextPage,
      child: Column(
        children: [
          if (widget.header != null) widget.header!,
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final metrics = EInkGridMetrics.forComicGrid(
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  briefMode: briefMode,
                  scale: scale,
                );
                if (_itemsPerPage != metrics.itemsPerPage) {
                  _itemsPerPage = metrics.itemsPerPage;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() {});
                  });
                }
                final currentPage = EInkGridMetrics.clampPage(
                  _page,
                  _visibleComics.length,
                  _itemsPerPage,
                );
                if (currentPage != _page) {
                  _page = currentPage;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() {});
                  });
                }
                if (_visibleComics.isEmpty) {
                  return widget.emptyWidget ??
                      Center(
                        child: Text(
                          "Empty".tl,
                          style: ts.s16,
                        ),
                      );
                }
                final (start, end) = EInkGridMetrics.sliceRange(
                  currentPage,
                  _visibleComics.length,
                  _itemsPerPage,
                );
                final slice = _visibleComics.sublist(start, end);
                return CustomScrollView(
                  controller: _scrollController,
                  primary: false,
                  physics: const NeverScrollableScrollPhysics(),
                  slivers: [
                    SliverGridComics(
                      comics: slice,
                      selections: widget.selections,
                      badgeBuilder: widget.badgeBuilder,
                      menuBuilder: widget.menuBuilder,
                      onTap: widget.onTap,
                      onLongPressed: widget.onLongPressed,
                    ),
                  ],
                );
              },
            ),
          ),
          EInkPageBar(
            pageLabel: "${_page + 1} / $_totalPages",
            canPrev: _page > 0,
            canNext: _page + 1 < _totalPages,
            onPrev: _prevPage,
            onNext: _nextPage,
            includeBottomPadding: widget.includeBottomPadding,
            onTapPage: _totalPages > 1
                ? () => showEInkJumpPageDialog(
                      context: context,
                      currentPage: _page + 1,
                      maxPage: _totalPages,
                      onJump: _jumpToPage,
                    )
                : null,
          ),
        ],
      ),
    );
  }
}

/// Wraps a variable-height scrollable child with discrete screen-step button
/// paging and physical key support for E-Ink screens (no smooth scrolling).
class EInkPagedScrollView extends StatefulWidget {
  const EInkPagedScrollView({
    super.key,
    required this.child,
    this.header,
    this.priority = 50,
    this.isRootRoute = false,
    this.includeBottomPadding = true,
    this.alwaysShowBar = false,
  });

  final Widget child;
  final Widget? header;
  final int priority;
  final bool isRootRoute;
  final bool includeBottomPadding;
  final bool alwaysShowBar;

  @override
  State<EInkPagedScrollView> createState() => _EInkPagedScrollViewState();
}

class _EInkPagedScrollViewState extends State<EInkPagedScrollView> {
  final ScrollController _controller =
      ScrollController(keepScrollOffset: false);
  double _pixels = 0;
  double _maxExtent = 0;
  double _viewport = 1;

  void _syncMetrics() {
    if (!_controller.hasClients || !mounted) return;
    final pos = _controller.position;
    if (pos.pixels != _pixels ||
        pos.maxScrollExtent != _maxExtent ||
        pos.viewportDimension != _viewport) {
      setState(() {
        _pixels = pos.pixels;
        _maxExtent = pos.maxScrollExtent;
        _viewport = math.max(1.0, pos.viewportDimension);
      });
    }
  }

  @override
  void initState() {
    super.initState();
    _controller.addListener(_syncMetrics);
    WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
  }

  @override
  void dispose() {
    _controller.removeListener(_syncMetrics);
    _controller.dispose();
    super.dispose();
  }

  double get _step => math.max(100.0, _viewport * 0.9);

  int get _totalPages =>
      _maxExtent <= 4 ? 1 : (_maxExtent / _step).ceil() + 1;

  int get _currentPage {
    if (_maxExtent <= 4) return 1;
    if (_pixels >= _maxExtent - 4) return _totalPages;
    return ((_pixels / _step).round() + 1).clamp(1, _totalPages);
  }

  void _prevPage() {
    if (!_controller.hasClients) return;
    final target = (_controller.offset - _step).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.jumpTo(target);
    _syncMetrics();
  }

  void _nextPage() {
    if (!_controller.hasClients) return;
    final target = (_controller.offset + _step).clamp(
      0.0,
      _controller.position.maxScrollExtent,
    );
    _controller.jumpTo(target);
    _syncMetrics();
  }

  @override
  Widget build(BuildContext context) {
    final canScroll = _maxExtent > 4;
    return EInkPageTurnScope(
      priority: widget.priority,
      isRootRoute: widget.isRootRoute,
      onPrev: _prevPage,
      onNext: _nextPage,
      child: Column(
        children: [
          if (widget.header != null) widget.header!,
          Expanded(
            child: NotificationListener<ScrollMetricsNotification>(
              onNotification: (_) {
                WidgetsBinding.instance.addPostFrameCallback((_) => _syncMetrics());
                return false;
              },
              child: SingleChildScrollView(
                controller: _controller,
                primary: false,
                physics: const NeverScrollableScrollPhysics(),
                child: widget.child,
              ),
            ),
          ),
          if (canScroll || widget.alwaysShowBar)
            EInkPageBar(
              pageLabel: "$_currentPage / $_totalPages",
              canPrev: _pixels > 4,
              canNext: _pixels < _maxExtent - 4,
              onPrev: _prevPage,
              onNext: _nextPage,
              includeBottomPadding: widget.includeBottomPadding,
            ),
        ],
      ),
    );
  }
}

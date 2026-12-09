import 'package:flutter/material.dart';
import 'package:venera/components/components.dart';
import 'package:venera/foundation/app.dart';
import 'package:venera/foundation/appdata.dart';
import 'package:venera/foundation/comic_source/comic_source.dart';
import 'package:venera/foundation/global_state.dart';
import 'package:venera/foundation/res.dart';
import 'package:venera/pages/comic_source_page.dart';
import 'package:venera/pages/settings/settings_page.dart';
import 'package:venera/utils/eink.dart';
import 'package:venera/utils/ext.dart';
import 'package:venera/utils/translations.dart';

class ExplorePage extends StatefulWidget {
  const ExplorePage({super.key});

  @override
  State<ExplorePage> createState() => _ExplorePageState();
}

class _ExplorePageState extends State<ExplorePage>
    with TickerProviderStateMixin, AutomaticKeepAliveClientMixin<ExplorePage> {
  late TabController controller;

  bool showFB = true;

  double location = 0;

  late List<String> pages;

  void onSettingsChanged() {
    var explorePages = List<String>.from(appdata.settings["explore_pages"]);
    var all = ComicSource.all()
        .map((e) => e.explorePages)
        .expand((e) => e.map((e) => e.title))
        .toList();
    explorePages = explorePages.where((e) => all.contains(e)).toList();
    if (!pages.isEqualTo(explorePages)) {
      setState(() {
        pages = explorePages;
        controller = TabController(
          length: pages.length,
          vsync: this,
        );
      });
    }
  }

  void onNaviItemTapped(int index) {
    if (index == 2) {
      int page = controller.index;
      String currentPageId = pages[page];
      GlobalState.find<_SingleExplorePageState>(currentPageId).toTop();
    }
  }

  void addPage() {
    showPopUpWidget(App.rootContext, setExplorePagesWidget());
  }

  NaviPaneState? naviPane;

  @override
  void initState() {
    pages = List<String>.from(appdata.settings["explore_pages"]);
    var all = ComicSource.all()
        .map((e) => e.explorePages)
        .expand((e) => e.map((e) => e.title))
        .toList();
    pages = pages.where((e) => all.contains(e)).toList();
    controller = TabController(
      length: pages.length,
      vsync: this,
    );
    appdata.settings.addListener(onSettingsChanged);
    NaviPane.of(context).addNaviItemTapListener(onNaviItemTapped);
    super.initState();
  }

  @override
  void didChangeDependencies() {
    naviPane = NaviPane.of(context);
    super.didChangeDependencies();
  }

  @override
  void dispose() {
    controller.dispose();
    appdata.settings.removeListener(onSettingsChanged);
    naviPane?.removeNaviItemTapListener(onNaviItemTapped);
    super.dispose();
  }

  void refresh() {
    int page = controller.index;
    String currentPageId = pages[page];
    GlobalState.find<_SingleExplorePageState>(currentPageId).refresh();
  }

  Widget buildFAB() => Material(
        color: Colors.transparent,
        child: FloatingActionButton(
          key: const Key("FAB"),
          onPressed: refresh,
          child: const Icon(Icons.refresh),
        ),
      );

  Tab buildTab(String i) {
    var comicSource = ComicSource.all()
        .firstWhere((e) => e.explorePages.any((e) => e.title == i));
    return Tab(text: i.ts(comicSource.key), key: Key(i));
  }

  Widget buildBody(String i) => Material(
        child: _SingleExplorePage(i, key: PageStorageKey(i)),
      );

  Widget buildEmpty() {
    var msg = "No Explore Pages".tl;
    msg += '\n';
    VoidCallback onTap;
    if (ComicSource.isEmpty) {
      msg += "Please add some sources".tl;
      onTap = () {
        context.to(() => ComicSourcePage());
      };
    } else {
      msg += "Please check your settings".tl;
      onTap = addPage;
    }
    return NetworkError(
      message: msg,
      retry: onTap,
      withAppbar: false,
      buttonText: "Manage".tl,
    );
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (pages.isEmpty) {
      return buildEmpty();
    }

    final isEInk = EInk.enabled;

    Widget tabBar = Material(
      child: AppTabBar(
        key: PageStorageKey(pages.toString()),
        tabs: pages.map((e) => buildTab(e)).toList(),
        controller: controller,
        actionButton: isEInk
            ? Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  TabActionButton(
                    icon: const Icon(Icons.refresh),
                    text: "Refresh".tl,
                    onPressed: refresh,
                  ),
                  TabActionButton(
                    icon: const Icon(Icons.add),
                    text: "Add".tl,
                    onPressed: addPage,
                  ),
                ],
              )
            : TabActionButton(
                icon: const Icon(Icons.add),
                text: "Add".tl,
                onPressed: addPage,
              ),
      ),
    ).paddingTop(context.padding.top);

    return Stack(
      children: [
        Positioned.fill(
          child: Column(
            children: [
              tabBar,
              Expanded(
                child: NotificationListener<ScrollNotification>(
                  onNotification: (notifications) {
                    if (isEInk) return false;
                    if (notifications.metrics.axis == Axis.horizontal) {
                      if (!showFB) {
                        setState(() {
                          showFB = true;
                        });
                      }
                      return true;
                    }

                    var current = notifications.metrics.pixels;
                    var overflow = notifications.metrics.outOfRange;
                    if (current > location && current != 0 && showFB) {
                      setState(() {
                        showFB = false;
                      });
                    } else if ((current < location - 50 || current == 0) &&
                        !showFB) {
                      setState(() {
                        showFB = true;
                      });
                    }
                    if ((current > location || current < location - 50) &&
                        !overflow) {
                      location = current;
                    }
                    return false;
                  },
                  child: MediaQuery.removePadding(
                    context: context,
                    removeTop: true,
                    child: TabBarView(
                      controller: controller,
                      physics: isEInk
                          ? const NeverScrollableScrollPhysics()
                          : null,
                      children: pages.map((e) => buildBody(e)).toList(),
                    ),
                  ),
                ),
              )
            ],
          ),
        ),
        if (!isEInk)
          Positioned(
            right: 16,
            bottom: 16,
            child: AnimatedSwitcher(
              duration: const Duration(milliseconds: 150),
              reverseDuration: const Duration(milliseconds: 150),
              child: showFB ? buildFAB() : const SizedBox(),
              transitionBuilder: (widget, animation) {
                var tween = Tween<Offset>(
                    begin: const Offset(0, 1), end: const Offset(0, 0));
                return SlideTransition(
                  position: tween.animate(animation),
                  child: widget,
                );
              },
            ),
          )
      ],
    );
  }

  @override
  bool get wantKeepAlive => true;
}

class _SingleExplorePage extends StatefulWidget {
  const _SingleExplorePage(this.title, {super.key});

  final String title;

  @override
  State<_SingleExplorePage> createState() => _SingleExplorePageState();
}

class _SingleExplorePageState extends AutomaticGlobalState<_SingleExplorePage>
    with AutomaticKeepAliveClientMixin<_SingleExplorePage> {
  late final ExplorePageData data;

  late final String comicSourceKey;

  bool _wantKeepAlive = true;

  var scrollController = ScrollController();

  VoidCallback? refreshHandler;

  void onSettingsChanged() {
    var explorePages = appdata.settings["explore_pages"];
    if (!explorePages.contains(widget.title)) {
      _wantKeepAlive = false;
      updateKeepAlive();
    }
  }

  @override
  void initState() {
    super.initState();
    for (var source in ComicSource.all()) {
      for (var d in source.explorePages) {
        if (d.title == widget.title) {
          data = d;
          comicSourceKey = source.key;
          return;
        }
      }
    }
    appdata.settings.addListener(onSettingsChanged);
    throw "Explore Page ${widget.title} Not Found!";
  }

  @override
  void dispose() {
    appdata.settings.removeListener(onSettingsChanged);
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    super.build(context);
    if (data.loadMultiPart != null) {
      return _MultiPartExplorePage(
        key: const PageStorageKey("comic_list"),
        data: data,
        controller: scrollController,
        comicSourceKey: comicSourceKey,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else if (data.loadPage != null || data.loadNext != null) {
      return ComicList(
        enablePageStorage: true,
        includeBottomPadding: false,
        loadPage: data.loadPage,
        loadNext: data.loadNext,
        key: const PageStorageKey("comic_list"),
        controller: scrollController,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else if (data.loadMixed != null) {
      return _MixedExplorePage(
        data,
        comicSourceKey,
        key: const PageStorageKey("comic_list"),
        controller: scrollController,
        refreshHandlerCallback: (c) {
          refreshHandler = c;
        },
      );
    } else {
      return const Center(
        child: Text("Empty Page"),
      );
    }
  }

  @override
  Object? get key => widget.title;

  @override
  void refresh() {
    refreshHandler?.call();
  }

  @override
  bool get wantKeepAlive => _wantKeepAlive;

  void toTop() {
    if (scrollController.hasClients) {
      scrollController.animateTo(
        scrollController.position.minScrollExtent,
        duration: const Duration(milliseconds: 200),
        curve: Curves.easeInOut,
      );
    }
  }
}

class _MixedExplorePage extends StatefulWidget {
  const _MixedExplorePage(this.data, this.sourceKey,
      {super.key, this.controller, required this.refreshHandlerCallback});

  final ExplorePageData data;

  final String sourceKey;

  final ScrollController? controller;

  final void Function(VoidCallback c) refreshHandlerCallback;

  @override
  State<_MixedExplorePage> createState() => _MixedExplorePageState();
}

class _MixedExplorePageState
    extends MultiPageLoadingState<_MixedExplorePage, Object> {
  int _einkPage = 0;
  int _einkItemsPerPage = 1;
  final ScrollController _einkScrollController =
      ScrollController(keepScrollOffset: false);

  @override
  void dispose() {
    _einkScrollController.dispose();
    super.dispose();
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    widget.refreshHandlerCallback(refresh);
  }

  void refresh() {
    _einkPage = 0;
    reset();
  }

  List<_EInkExploreSlice> _buildEInkSlices(List<Object> data, int itemsPerPage) {
    final slices = <_EInkExploreSlice>[];
    final looseComics = <Comic>[];

    void flushLoose() {
      final visible = looseComics.where((c) => isBlocked(c) == null).toList();
      if (visible.isEmpty) return;
      final count = EInkGridMetrics.pageCount(visible.length, itemsPerPage);
      for (var p = 0; p < count; p++) {
        final (start, end) =
            EInkGridMetrics.sliceRange(p, visible.length, itemsPerPage);
        slices.add(
          _EInkExploreSlice(
            comics: visible.sublist(start, end),
          ),
        );
      }
      looseComics.clear();
    }

    for (var item in data) {
      if (item is ExplorePagePart) {
        flushLoose();
        final visible = item.comics.where((c) => isBlocked(c) == null).toList();
        final count = EInkGridMetrics.pageCount(visible.length, itemsPerPage);
        for (var p = 0; p < count; p++) {
          final (start, end) =
              EInkGridMetrics.sliceRange(p, visible.length, itemsPerPage);
          slices.add(
            _EInkExploreSlice(
              title: item.title,
              viewMore: item.viewMore,
              comics: visible.sublist(start, end),
            ),
          );
        }
      } else if (item is List<Comic>) {
        looseComics.addAll(item);
      }
    }
    flushLoose();
    return slices;
  }

  Widget _buildEInkContent(BuildContext context, List<Object> data) {
    final briefMode = appdata.settings['comicDisplayMode'] == 'brief';
    final scale = (appdata.settings['comicTileScale'] as num).toDouble();
    final slices = _buildEInkSlices(data, _einkItemsPerPage);
    final total = slices.isEmpty ? 1 : slices.length;
    if (_einkPage >= total) {
      _einkPage = total - 1;
    }

    void onPrev() {
      if (_einkPage > 0) {
        setState(() {
          _einkPage--;
        });
      }
    }

    void onNext() {
      if (_einkPage + 1 < slices.length) {
        setState(() {
          _einkPage++;
        });
      } else if (haveNextPage && !isLoading) {
        final prevCount = slices.length;
        nextPage();
        setState(() {
          _einkPage = prevCount;
        });
      }
    }

    final current = slices.isEmpty ? null : slices[_einkPage];
    final hasHeader = current?.title != null;

    return EInkPageTurnScope(
      onPrev: onPrev,
      onNext: onNext,
      child: Column(
        children: [
          if (hasHeader)
            _EInkExplorePartHeader(
              title: current!.title!,
              viewMore: current.viewMore,
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final metrics = EInkGridMetrics.forComicGrid(
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  briefMode: briefMode,
                  scale: scale,
                );
                if (_einkItemsPerPage != metrics.itemsPerPage) {
                  _einkItemsPerPage = metrics.itemsPerPage;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() {});
                  });
                }
                if (current == null || current.comics.isEmpty) {
                  return Center(child: Text("Empty".tl, style: ts.s16));
                }
                return CustomScrollView(
                  key: PageStorageKey('eink_explore_scroll_$_einkPage'),
                  controller: _einkScrollController,
                  primary: false,
                  physics: const NeverScrollableScrollPhysics(),
                  slivers: [
                    SliverGridComics(comics: current.comics),
                  ],
                );
              },
            ),
          ),
          EInkPageBar(
            pageLabel: isLoading
                ? "${_einkPage + 1} / $total..."
                : "${_einkPage + 1} / ${haveNextPage ? '$total+' : '$total'}",
            canPrev: _einkPage > 0,
            canNext: (_einkPage + 1 < slices.length) || (haveNextPage && !isLoading),
            onPrev: onPrev,
            onNext: onNext,
            includeBottomPadding: false,
          ),
        ],
      ),
    );
  }

  Iterable<Widget> buildSlivers(BuildContext context, List<Object> data) sync* {
    List<Comic> cache = [];
    for (var part in data) {
      if (part is ExplorePagePart) {
        if (cache.isNotEmpty) {
          yield SliverGridComics(
            comics: (cache),
          );
          yield const SliverToBoxAdapter(child: Divider());
          cache.clear();
        }
        yield* _buildExplorePagePart(part, widget.sourceKey);
        yield const SliverToBoxAdapter(child: Divider());
      } else {
        cache.addAll(part as List<Comic>);
      }
    }
    if (cache.isNotEmpty) {
      yield SliverGridComics(
        comics: (cache),
      );
    }
  }

  @override
  Widget buildContent(BuildContext context, List<Object> data) {
    if (EInk.enabled) {
      return _buildEInkContent(context, data);
    }
    return SmoothCustomScrollView(
      controller: widget.controller,
      slivers: [
        ...buildSlivers(context, data),
        const SliverListLoadingIndicator(),
      ],
    );
  }

  @override
  Future<Res<List<Object>>> loadData(int page) async {
    var res = await widget.data.loadMixed!(page);
    if (res.error) {
      return res;
    }
    for (var element in res.data) {
      if (element is! ExplorePagePart && element is! List<Comic>) {
        return const Res.error("function loadMixed return invalid data");
      }
    }
    return res;
  }
}

Iterable<Widget> _buildExplorePagePart(
    ExplorePagePart part, String sourceKey) sync* {
  Widget buildTitle(ExplorePagePart part) {
    return SliverToBoxAdapter(
      child: SizedBox(
        height: 60,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 10, 5, 10),
          child: Row(
            children: [
              Text(
                part.title,
                style:
                    const TextStyle(fontSize: 20, fontWeight: FontWeight.w500),
              ),
              const Spacer(),
              if (part.viewMore != null)
                TextButton(
                  onPressed: () {
                    var context = App.mainNavigatorKey!.currentContext!;
                    part.viewMore!.jump(context);
                  },
                  child: Text("View more".tl),
                )
            ],
          ),
        ),
      ),
    );
  }

  Widget buildComics(ExplorePagePart part) {
    return SliverGridComics(comics: part.comics);
  }

  yield buildTitle(part);
  yield buildComics(part);
}

class _MultiPartExplorePage extends StatefulWidget {
  const _MultiPartExplorePage({
    super.key,
    required this.data,
    required this.controller,
    required this.comicSourceKey,
    required this.refreshHandlerCallback,
  });

  final ExplorePageData data;

  final ScrollController controller;

  final String comicSourceKey;

  final void Function(VoidCallback c) refreshHandlerCallback;

  @override
  State<_MultiPartExplorePage> createState() => _MultiPartExplorePageState();
}

class _MultiPartExplorePageState extends State<_MultiPartExplorePage> {
  late final ExplorePageData data;

  List<ExplorePagePart>? parts;

  bool loading = true;

  String? message;

  int _einkPage = 0;

  int _einkItemsPerPage = 1;

  final ScrollController _einkScrollController =
      ScrollController(keepScrollOffset: false);

  Map<String, dynamic> get state => {
        "loading": loading,
        "message": message,
        "parts": parts,
        "einkPage": _einkPage,
      };

  void restoreState(dynamic state) {
    if (state is! Map) return;
    loading = state["loading"];
    message = state["message"];
    parts = state["parts"];
    _einkPage = (state["einkPage"] as int?) ?? 0;
  }

  @override
  void dispose() {
    _einkScrollController.dispose();
    super.dispose();
  }

  void storeState() {
    PageStorage.of(context).writeState(context, state);
  }

  void refresh() {
    setState(() {
      loading = true;
      message = null;
      parts = null;
      _einkPage = 0;
    });
    storeState();
  }

  @override
  void initState() {
    super.initState();
    data = widget.data;
  }

  @override
  void didChangeDependencies() {
    super.didChangeDependencies();
    restoreState(PageStorage.of(context).readState(context));
    widget.refreshHandlerCallback(refresh);
  }

  void load() async {
    var res = await data.loadMultiPart!();
    loading = false;
    if (mounted) {
      setState(() {
        if (res.error) {
          message = res.errorMessage;
        } else {
          parts = res.data;
        }
      });
      storeState();
    }
  }

  @override
  Widget build(BuildContext context) {
    if (loading) {
      load();
      return const Center(
        child: CircularProgressIndicator(),
      );
    } else if (message != null) {
      return NetworkError(
        message: message!,
        retry: () {
          setState(() {
            loading = true;
            message = null;
          });
        },
        withAppbar: false,
      );
    } else {
      return buildPage();
    }
  }

  Widget buildPage() {
    if (EInk.enabled) {
      return _buildEInkMultiPartPage();
    }
    return SmoothCustomScrollView(
      key: const PageStorageKey('scroll'),
      controller: widget.controller,
      slivers: _buildPage().toList(),
    );
  }

  Widget _buildEInkMultiPartPage() {
    final briefMode = appdata.settings['comicDisplayMode'] == 'brief';
    final scale = (appdata.settings['comicTileScale'] as num).toDouble();
    final slices = <_EInkExploreSlice>[];
    for (var part in parts!) {
      final visible = part.comics.where((c) => isBlocked(c) == null).toList();
      final count = EInkGridMetrics.pageCount(visible.length, _einkItemsPerPage);
      for (var p = 0; p < count; p++) {
        final (start, end) =
            EInkGridMetrics.sliceRange(p, visible.length, _einkItemsPerPage);
        slices.add(
          _EInkExploreSlice(
            title: part.title,
            viewMore: part.viewMore,
            comics: visible.sublist(start, end),
          ),
        );
      }
    }
    final total = slices.isEmpty ? 1 : slices.length;
    if (_einkPage >= total) {
      _einkPage = total - 1;
    }

    void onPrev() {
      if (_einkPage > 0) {
        setState(() {
          _einkPage--;
        });
        storeState();
      }
    }

    void onNext() {
      if (_einkPage + 1 < total) {
        setState(() {
          _einkPage++;
        });
        storeState();
      }
    }

    final current = slices.isEmpty ? null : slices[_einkPage];

    return EInkPageTurnScope(
      onPrev: onPrev,
      onNext: onNext,
      child: Column(
        children: [
          if (current?.title != null)
            _EInkExplorePartHeader(
              title: current!.title!,
              viewMore: current.viewMore,
            ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final metrics = EInkGridMetrics.forComicGrid(
                  width: constraints.maxWidth,
                  height: constraints.maxHeight,
                  briefMode: briefMode,
                  scale: scale,
                );
                if (_einkItemsPerPage != metrics.itemsPerPage) {
                  _einkItemsPerPage = metrics.itemsPerPage;
                  WidgetsBinding.instance.addPostFrameCallback((_) {
                    if (mounted) setState(() {});
                  });
                }
                if (current == null || current.comics.isEmpty) {
                  return Center(child: Text("Empty".tl, style: ts.s16));
                }
                return CustomScrollView(
                  key: PageStorageKey('eink_explore_scroll_$_einkPage'),
                  controller: _einkScrollController,
                  primary: false,
                  physics: const NeverScrollableScrollPhysics(),
                  slivers: [
                    SliverGridComics(comics: current.comics),
                  ],
                );
              },
            ),
          ),
          EInkPageBar(
            pageLabel: "${_einkPage + 1} / $total",
            canPrev: _einkPage > 0,
            canNext: _einkPage + 1 < total,
            onPrev: onPrev,
            onNext: onNext,
            includeBottomPadding: false,
            onTapPage: total > 1
                ? () => showEInkJumpPageDialog(
                      context: context,
                      currentPage: _einkPage + 1,
                      maxPage: total,
                      onJump: (p) {
                        setState(() {
                          _einkPage = (p - 1).clamp(0, total - 1);
                        });
                        storeState();
                      },
                    )
                : null,
          ),
        ],
      ),
    );
  }

  Iterable<Widget> _buildPage() sync* {
    for (var part in parts!) {
      yield* _buildExplorePagePart(part, widget.comicSourceKey);
    }
  }
}

class _EInkExploreSlice {
  const _EInkExploreSlice({
    this.title,
    this.viewMore,
    required this.comics,
  });

  final String? title;
  final PageJumpTarget? viewMore;
  final List<Comic> comics;
}

class _EInkExplorePartHeader extends StatelessWidget {
  const _EInkExplorePartHeader({
    required this.title,
    this.viewMore,
  });

  final String title;
  final PageJumpTarget? viewMore;

  @override
  Widget build(BuildContext context) {
    return Container(
      height: 48,
      padding: const EdgeInsets.fromLTRB(16, 4, 8, 4),
      decoration: BoxDecoration(
        border: Border(
          bottom: BorderSide(
            color: context.colorScheme.outlineVariant,
            width: 0.8,
          ),
        ),
      ),
      child: Row(
        children: [
          Expanded(
            child: Text(
              title,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: const TextStyle(fontSize: 18, fontWeight: FontWeight.w600),
            ),
          ),
          if (viewMore != null)
            OutlinedButton(
              onPressed: () {
                var ctx = App.mainNavigatorKey!.currentContext!;
                viewMore!.jump(ctx);
              },
              style: OutlinedButton.styleFrom(
                minimumSize: const Size(0, 32),
                padding: const EdgeInsets.symmetric(horizontal: 10),
              ),
              child: Text("View more".tl),
            ),
        ],
      ),
    );
  }
}

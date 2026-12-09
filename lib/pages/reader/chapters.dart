part of 'reader.dart';

class _ChaptersView extends StatefulWidget {
  const _ChaptersView(this.reader);

  final _ReaderState reader;

  @override
  State<_ChaptersView> createState() => _ChaptersViewState();
}

class _ChaptersViewState extends State<_ChaptersView> {
  bool desc = false;

  late final ScrollController _scrollController;

  var downloaded = <String>[];

  int _einkPage = 0;
  int _einkItemsPerPage = 10;
  bool _einkPageInitialized = false;

  @override
  void initState() {
    super.initState();
    int epIndex = widget.reader.chapter - 2;
    _scrollController = ScrollController(
      initialScrollOffset: (epIndex * 48.0 + 52).clamp(0, double.infinity),
    );
    var local = LocalManager().find(widget.reader.cid, widget.reader.type);
    if (local != null) {
      downloaded = local.downloadedChapters;
    }
  }

  @override
  Widget build(BuildContext context) {
    var chapters = widget.reader.widget.chapters!;
    var current = widget.reader.chapter - 1;
    if (EInk.enabled) {
      return _buildEInkChapters(context, chapters, current);
    }
    return Scaffold(
      body: SmoothCustomScrollView(
        controller: _scrollController,
        slivers: [
          SliverAppbar(
            style: AppbarStyle.shadow,
            title: Text("Chapters".tl),
            actions: [
              Tooltip(
                message: "Click to change the order".tl,
                child: TextButton.icon(
                  icon: Icon(
                    !desc ? Icons.arrow_upward : Icons.arrow_downward,
                    size: 18,
                  ),
                  label: Text(!desc ? "Ascending".tl : "Descending".tl),
                  onPressed: () {
                    setState(() {
                      desc = !desc;
                    });
                  },
                ),
              ),
            ],
          ),
          SliverList(
            delegate: SliverChildBuilderDelegate(
              (context, index) {
                if (desc) {
                  index = chapters.length - 1 - index;
                }
                var chapter = chapters.titles.elementAt(index);
                return _ChapterListTile(
                  onTap: () {
                    widget.reader.toChapter(index + 1);
                    Navigator.of(context).pop();
                  },
                  title: chapter,
                  isActive: current == index,
                  isDownloaded:
                      downloaded.contains(chapters.ids.elementAt(index)),
                );
              },
              childCount: chapters.length,
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildEInkChapters(
    BuildContext context,
    ComicChapters chapters,
    int current,
  ) {
    final totalPages =
        EInkGridMetrics.pageCount(chapters.length, _einkItemsPerPage);
    if (_einkPage >= totalPages) {
      _einkPage = totalPages - 1;
    }

    void onPrev() {
      if (_einkPage > 0) {
        setState(() {
          _einkPage--;
        });
      }
    }

    void onNext() {
      if (_einkPage + 1 < totalPages) {
        setState(() {
          _einkPage++;
        });
      }
    }

    return EInkPageTurnScope(
      isRootRoute: true,
      priority: 120,
      onPrev: onPrev,
      onNext: onNext,
      child: Scaffold(
        body: Column(
          children: [
            Appbar(
              title: Text("Chapters".tl),
              actions: [
                Tooltip(
                  message: "Click to change the order".tl,
                  child: TextButton.icon(
                    icon: Icon(
                      !desc ? Icons.arrow_upward : Icons.arrow_downward,
                      size: 18,
                    ),
                    label: Text(!desc ? "Ascending".tl : "Descending".tl),
                    onPressed: () {
                      setState(() {
                        desc = !desc;
                        _einkPage = 0;
                        _einkPageInitialized = true;
                      });
                    },
                  ),
                ),
              ],
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  final perPage =
                      (constraints.maxHeight / 48.0).floor().clamp(1, 50);
                  if (_einkItemsPerPage != perPage || !_einkPageInitialized) {
                    final changed = _einkItemsPerPage != perPage;
                    _einkItemsPerPage = perPage;
                    if (!_einkPageInitialized) {
                      _einkPageInitialized = true;
                      final visualCur =
                          desc ? (chapters.length - 1 - current) : current;
                      _einkPage = EInkGridMetrics.clampPage(
                        visualCur ~/ math.max(1, _einkItemsPerPage),
                        chapters.length,
                        _einkItemsPerPage,
                      );
                    }
                    if (changed) {
                      WidgetsBinding.instance.addPostFrameCallback((_) {
                        if (mounted) setState(() {});
                      });
                    }
                  }
                  final (start, end) = EInkGridMetrics.sliceRange(
                    _einkPage,
                    chapters.length,
                    _einkItemsPerPage,
                  );
                  return ListView.builder(
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemCount: end - start,
                    itemBuilder: (context, localIdx) {
                      var index = start + localIdx;
                      if (desc) {
                        index = chapters.length - 1 - index;
                      }
                      var chapter = chapters.titles.elementAt(index);
                      return _ChapterListTile(
                        onTap: () {
                          widget.reader.toChapter(index + 1);
                          Navigator.of(context).pop();
                        },
                        title: chapter,
                        isActive: current == index,
                        isDownloaded:
                            downloaded.contains(chapters.ids.elementAt(index)),
                      );
                    },
                  );
                },
              ),
            ),
            EInkPageBar(
              pageLabel: "${_einkPage + 1} / $totalPages",
              canPrev: _einkPage > 0,
              canNext: _einkPage + 1 < totalPages,
              onPrev: onPrev,
              onNext: onNext,
              includeBottomPadding: false,
              compact: true,
              onTapPage: totalPages > 1
                  ? () => showEInkJumpPageDialog(
                        context: context,
                        currentPage: _einkPage + 1,
                        maxPage: totalPages,
                        onJump: (p) {
                          setState(() {
                            _einkPage = (p - 1).clamp(0, totalPages - 1);
                          });
                        },
                      )
                  : null,
            ),
          ],
        ),
      ),
    );
  }
}

class _GroupedChaptersView extends StatefulWidget {
  const _GroupedChaptersView(this.reader);

  final _ReaderState reader;

  @override
  State<_GroupedChaptersView> createState() => _GroupedChaptersViewState();
}

class _GroupedChaptersViewState extends State<_GroupedChaptersView>
    with SingleTickerProviderStateMixin {
  ComicChapters get chapters => widget.reader.widget.chapters!;

  late final TabController tabController;

  late final ScrollController _scrollController;

  late final String initialGroupName;

  var downloaded = <String>[];

  int _einkGroupIndex = 0;
  int _einkPage = 0;
  int _einkItemsPerPage = 10;
  bool _einkPageInitialized = false;

  @override
  void initState() {
    super.initState();
    int index = 0;
    int epIndex = widget.reader.chapter - 1;
    while (epIndex >= 0) {
      epIndex -= chapters.getGroupByIndex(index).length;
      index++;
    }
    _einkGroupIndex = (index - 1).clamp(0, math.max(0, chapters.groups.length - 1));
    tabController = TabController(
      length: chapters.groups.length,
      vsync: this,
      initialIndex: index - 1,
    );
    initialGroupName = chapters.groups.elementAt(index - 1);
    var epIndexAtGroup = widget.reader.chapter - 1;
    for (var i = 0; i < index - 1; i++) {
      epIndexAtGroup -= chapters.getGroupByIndex(i).length;
    }
    _scrollController = ScrollController(
      initialScrollOffset: (epIndexAtGroup * 48.0).clamp(0, double.infinity),
    );
    var local = LocalManager().find(widget.reader.cid, widget.reader.type);
    if (local != null) {
      downloaded = local.downloadedChapters;
    }
  }

  @override
  Widget build(BuildContext context) {
    if (EInk.enabled) {
      return _buildEInkGroupedChapters(context);
    }
    return Column(
      children: [
        Appbar(title: Text("Chapters".tl)),
        AppTabBar(
          controller: tabController,
          tabs: chapters.groups.map((e) => Tab(text: e)).toList(),
        ),
        Expanded(
          child: TabViewBody(
            controller: tabController,
            children: chapters.groups.map(buildGroup).toList(),
          ),
        ),
      ],
    );
  }

  Widget buildGroup(String groupName) {
    var group = chapters.getGroup(groupName);
    return SmoothCustomScrollView(
      controller: initialGroupName == groupName ? _scrollController : null,
      slivers: [
        SliverList(
          delegate: SliverChildBuilderDelegate(
            (context, index) {
              var name = group.values.elementAt(index);
              var i = 0;
              for (var g in chapters.groups) {
                if (g == groupName) {
                  break;
                }
                i += chapters.getGroup(g).length;
              }
              i += index + 1;
              return _ChapterListTile(
                onTap: () {
                  widget.reader.toChapter(i);
                  context.pop();
                },
                title: name,
                isActive: widget.reader.chapter == i,
                isDownloaded: downloaded.contains(group.keys.elementAt(index)),
              );
            },
            childCount: group.length,
          ),
        ),
      ],
    );
  }

  Widget _buildEInkGroupedChapters(BuildContext context) {
    final groupName = chapters.groups.elementAt(_einkGroupIndex);
    final group = chapters.getGroup(groupName);
    var groupBaseOffset = 0;
    for (var g in chapters.groups) {
      if (g == groupName) break;
      groupBaseOffset += chapters.getGroup(g).length;
    }
    final totalPages = EInkGridMetrics.pageCount(group.length, _einkItemsPerPage);
    if (_einkPage >= totalPages) {
      _einkPage = totalPages - 1;
    }

    void onPrev() {
      if (_einkPage > 0) {
        setState(() {
          _einkPage--;
        });
      }
    }

    void onNext() {
      if (_einkPage + 1 < totalPages) {
        setState(() {
          _einkPage++;
        });
      }
    }

    return EInkPageTurnScope(
      isRootRoute: true,
      priority: 120,
      onPrev: onPrev,
      onNext: onNext,
      child: Column(
        children: [
          Appbar(title: Text("Chapters".tl)),
          Container(
            width: double.infinity,
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
            decoration: BoxDecoration(
              border: Border(
                bottom: BorderSide(
                  color: context.colorScheme.outlineVariant,
                  width: 0.8,
                ),
              ),
            ),
            child: Wrap(
              spacing: 6,
              runSpacing: 6,
              children: [
                for (var g = 0; g < chapters.groups.length; g++)
                  ChoiceChip(
                    label: Text(chapters.groups.elementAt(g)),
                    selected: g == _einkGroupIndex,
                    showCheckmark: false,
                    selectedColor: context.colorScheme.primary,
                    labelStyle: TextStyle(
                      color: g == _einkGroupIndex
                          ? context.colorScheme.onPrimary
                          : context.colorScheme.onSurface,
                      fontWeight: FontWeight.w600,
                    ),
                    side: BorderSide(
                      color: context.colorScheme.outline,
                      width: 1.0,
                    ),
                    onSelected: (_) {
                      if (g == _einkGroupIndex) return;
                      setState(() {
                        _einkGroupIndex = g;
                        _einkPage = 0;
                        _einkPageInitialized = true;
                      });
                    },
                  ),
              ],
            ),
          ),
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final perPage =
                    (constraints.maxHeight / 48.0).floor().clamp(1, 50);
                if (_einkItemsPerPage != perPage || !_einkPageInitialized) {
                  final changed = _einkItemsPerPage != perPage;
                  _einkItemsPerPage = perPage;
                  if (!_einkPageInitialized) {
                    _einkPageInitialized = true;
                    final curInGroup = widget.reader.chapter - 1 - groupBaseOffset;
                    if (curInGroup >= 0 && curInGroup < group.length) {
                      _einkPage = EInkGridMetrics.clampPage(
                        curInGroup ~/ math.max(1, _einkItemsPerPage),
                        group.length,
                        _einkItemsPerPage,
                      );
                    }
                  }
                  if (changed) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                  }
                }
                final (start, end) = EInkGridMetrics.sliceRange(
                  _einkPage,
                  group.length,
                  _einkItemsPerPage,
                );
                return ListView.builder(
                  primary: false,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  itemCount: end - start,
                  itemBuilder: (context, localIdx) {
                    final index = start + localIdx;
                    final name = group.values.elementAt(index);
                    final i = groupBaseOffset + index + 1;
                    return _ChapterListTile(
                      onTap: () {
                        widget.reader.toChapter(i);
                        context.pop();
                      },
                      title: name,
                      isActive: widget.reader.chapter == i,
                      isDownloaded:
                          downloaded.contains(group.keys.elementAt(index)),
                    );
                  },
                );
              },
            ),
          ),
          EInkPageBar(
            pageLabel: "${_einkPage + 1} / $totalPages",
            canPrev: _einkPage > 0,
            canNext: _einkPage + 1 < totalPages,
            onPrev: onPrev,
            onNext: onNext,
            includeBottomPadding: false,
            compact: true,
            onTapPage: totalPages > 1
                ? () => showEInkJumpPageDialog(
                      context: context,
                      currentPage: _einkPage + 1,
                      maxPage: totalPages,
                      onJump: (p) {
                        setState(() {
                          _einkPage = (p - 1).clamp(0, totalPages - 1);
                        });
                      },
                    )
                : null,
          ),
        ],
      ),
    );
  }
}

class _ChapterListTile extends StatelessWidget {
  const _ChapterListTile({
    required this.title,
    required this.isActive,
    required this.isDownloaded,
    required this.onTap,
  });

  final String title;

  final bool isActive;

  final bool isDownloaded;

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        height: 48,
        padding: const EdgeInsets.symmetric(horizontal: 16),
        decoration: BoxDecoration(
          border: Border(
            left: BorderSide(
              color:
                  isActive ? context.colorScheme.primary : Colors.transparent,
              width: 4,
            ),
          ),
        ),
        child: Row(
          children: [
            Text(
              title,
              style: isActive
                  ? ts.withColor(context.colorScheme.primary).bold.s16
                  : ts.s16,
            ),
            const Spacer(),
            if (isDownloaded)
              Icon(
                Icons.download_done_rounded,
                color: context.colorScheme.secondary,
              ),
          ],
        ),
      ),
    );
  }
}

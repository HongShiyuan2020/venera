part of 'comic_page.dart';

class _ComicChapters extends StatelessWidget {
  const _ComicChapters({this.history, required this.groupedMode});

  final History? history;

  final bool groupedMode;

  @override
  Widget build(BuildContext context) {
    return groupedMode
        ? _GroupedComicChapters(history)
        : _NormalComicChapters(history);
  }
}

class _NormalComicChapters extends StatefulWidget {
  const _NormalComicChapters(this.history);

  final History? history;

  @override
  State<_NormalComicChapters> createState() => _NormalComicChaptersState();
}

class _NormalComicChaptersState extends State<_NormalComicChapters> {
  late _ComicPageState state;

  late bool reverse;

  bool showAll = false;

  late History? history;

  late ComicChapters chapters;

  @override
  void initState() {
    super.initState();
    reverse = appdata.settings["reverseChapterOrder"] ?? false;
    history = widget.history;
  }

  @override
  void didChangeDependencies() {
    state = context.findAncestorStateOfType<_ComicPageState>()!;
    chapters = state.comic.chapters!;
    super.didChangeDependencies();
  }

  @override
  void didUpdateWidget(covariant _NormalComicChapters oldWidget) {
    super.didUpdateWidget(oldWidget);
    setState(() {
      history = widget.history;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constrains) {
        int length = chapters.length;
        bool canShowAll = showAll;
        if (!showAll) {
          var width = constrains.crossAxisExtent - 16;
          var crossItems = width ~/ 200;
          if (width % 200 != 0) {
            crossItems += 1;
          }
          length = math.min(length, crossItems * 8);
          if (length == chapters.length) {
            canShowAll = true;
          }
        }

        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: ListTile(
                title: Text("Chapters".tl),
                trailing: Tooltip(
                  message: "Order".tl,
                  child: IconButton(
                    icon: Icon(reverse
                        ? Icons.vertical_align_top
                        : Icons.vertical_align_bottom_outlined),
                    onPressed: () {
                      setState(() {
                        reverse = !reverse;
                      });
                    },
                  ),
                ),
              ),
            ),
            SliverGrid(
              delegate: SliverChildBuilderDelegate(
                childCount: length,
                (context, i) {
                  if (reverse) {
                    i = chapters.length - i - 1;
                  }
                  var key = chapters.ids.elementAt(i);
                  var value = chapters[key]!;
                  bool visited = (history?.readEpisode ?? {}).contains(i + 1);
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                    child: Material(
                      color: context.colorScheme.surfaceContainer,
                      borderRadius: BorderRadius.circular(16),
                      child: InkWell(
                        onTap: () => state.read(i + 1),
                        borderRadius: BorderRadius.circular(16),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Center(
                            child: Text(
                              value,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: visited
                                    ? context.colorScheme.outline
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              gridDelegate: const SliverGridDelegateWithFixedHeight(
                maxCrossAxisExtent: 250,
                itemHeight: 48,
              ),
            ).sliverPadding(const EdgeInsets.symmetric(horizontal: 8)),
            if (!canShowAll)
              SliverToBoxAdapter(
                child: Align(
                  alignment: Alignment.center,
                  child: TextButton.icon(
                    icon: const Icon(Icons.arrow_drop_down),
                    onPressed: () {
                      setState(() {
                        showAll = true;
                      });
                    },
                    label: Text("${"Show all".tl} (${chapters.length})"),
                  ).paddingTop(12),
                ),
              ),
            const SliverToBoxAdapter(
              child: Divider(),
            ),
          ],
        );
      },
    );
  }
}

class _GroupedComicChapters extends StatefulWidget {
  const _GroupedComicChapters(this.history);

  final History? history;

  @override
  State<_GroupedComicChapters> createState() => _GroupedComicChaptersState();
}

class _GroupedComicChaptersState extends State<_GroupedComicChapters>
    with SingleTickerProviderStateMixin {
  late _ComicPageState state;

  late bool reverse;

  bool showAll = false;

  late History? history;

  late ComicChapters chapters;

  late TabController tabController;

  late int index;

  @override
  void initState() {
    super.initState();
    reverse = appdata.settings["reverseChapterOrder"] ?? false;
    history = widget.history;
    if (history?.group != null) {
      index = history!.group! - 1;
    } else {
      index = 0;
    }
  }

  @override
  void didChangeDependencies() {
    state = context.findAncestorStateOfType<_ComicPageState>()!;
    chapters = state.comic.chapters!;
    tabController = TabController(
      initialIndex: index,
      length: chapters.ids.length,
      vsync: this,
    );
    tabController.addListener(onTabChange);
    super.didChangeDependencies();
  }

  void onTabChange() {
    if (index != tabController.index) {
      setState(() {
        index = tabController.index;
      });
    }
  }

  @override
  void didUpdateWidget(covariant _GroupedComicChapters oldWidget) {
    super.didUpdateWidget(oldWidget);
    setState(() {
      history = widget.history;
    });
  }

  @override
  Widget build(BuildContext context) {
    return SliverLayoutBuilder(
      builder: (context, constrains) {
        var group = chapters.getGroupByIndex(index);
        int length = group.length;
        bool canShowAll = showAll;
        if (!showAll) {
          var width = constrains.crossAxisExtent - 16;
          var crossItems = width ~/ 200;
          if (width % 200 != 0) {
            crossItems += 1;
          }
          length = math.min(length, crossItems * 8);
          if (length == group.length) {
            canShowAll = true;
          }
        }

        return SliverMainAxisGroup(
          slivers: [
            SliverToBoxAdapter(
              child: ListTile(
                title: Text("Chapters".tl),
                trailing: Tooltip(
                  message: "Order".tl,
                  child: IconButton(
                    icon: Icon(reverse
                        ? Icons.vertical_align_top
                        : Icons.vertical_align_bottom_outlined),
                    onPressed: () {
                      setState(() {
                        reverse = !reverse;
                      });
                    },
                  ),
                ),
              ),
            ),
            SliverToBoxAdapter(
              child: AppTabBar(
                withUnderLine: false,
                controller: tabController,
                tabs: chapters.groups.map((e) => Tab(text: e)).toList(),
              ),
            ),
            SliverPadding(padding: const EdgeInsets.only(top: 8)),
            SliverGrid(
              delegate: SliverChildBuilderDelegate(
                childCount: length,
                (context, i) {
                  if (reverse) {
                    i = group.length - i - 1;
                  }
                  var key = group.keys.elementAt(i);
                  var value = group[key]!;
                  var chapterIndex = 0;
                  for (var j = 0; j < chapters.groupCount; j++) {
                    if (j == index) {
                      chapterIndex += i;
                      break;
                    }
                    chapterIndex += chapters.getGroupByIndex(j).length;
                  }
                  String rawIndex = (chapterIndex + 1).toString();
                  String groupedIndex = "${index + 1}-${i + 1}";
                  bool visited = false;
                  if (history != null) {
                    visited = history!.readEpisode.contains(groupedIndex) ||
                        history!.readEpisode.contains(rawIndex);
                  }
                  return Padding(
                    padding: const EdgeInsets.fromLTRB(4, 4, 4, 4),
                    child: Material(
                      color: context.colorScheme.surfaceContainerLow,
                      borderRadius: BorderRadius.circular(12),
                      child: InkWell(
                        onTap: () => state.read(chapterIndex + 1),
                        borderRadius: BorderRadius.circular(12),
                        child: Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Center(
                            child: Text(
                              value,
                              maxLines: 1,
                              textAlign: TextAlign.center,
                              overflow: TextOverflow.ellipsis,
                              style: TextStyle(
                                color: visited
                                    ? context.colorScheme.outline
                                    : null,
                              ),
                            ),
                          ),
                        ),
                      ),
                    ),
                  );
                },
              ),
              gridDelegate: const SliverGridDelegateWithFixedHeight(
                maxCrossAxisExtent: 250,
                itemHeight: 48,
              ),
            ).sliverPadding(const EdgeInsets.symmetric(horizontal: 8)),
            if (!canShowAll)
              SliverToBoxAdapter(
                child: Align(
                  alignment: Alignment.center,
                  child: TextButton.icon(
                    icon: const Icon(Icons.arrow_drop_down),
                    onPressed: () {
                      setState(() {
                        showAll = true;
                      });
                    },
                    label: Text("${"Show all".tl} (${group.length})"),
                  ).paddingTop(12),
                ),
              ),
            const SliverToBoxAdapter(
              child: Divider(),
            ),
          ],
        );
      },
    );
  }
}

/// Non-scrolling, button-paged chapter selector for E-Ink mode on [ComicPage].
/// Supports both normal and grouped chapters, ordering toggle, jump-to-page,
/// last-read highlighting, and physical page-turn keys.
class _EInkComicChaptersPanel extends StatefulWidget {
  const _EInkComicChaptersPanel({
    required this.history,
    required this.chapters,
    required this.onSelectChapter,
  });

  final History? history;
  final ComicChapters chapters;
  final void Function(int chapterOneBased) onSelectChapter;

  @override
  State<_EInkComicChaptersPanel> createState() =>
      _EInkComicChaptersPanelState();
}

class _EInkComicChaptersPanelState extends State<_EInkComicChaptersPanel> {
  late bool _reverse;
  late int _groupIndex;
  int _page = 0;
  int _itemsPerPage = 1;
  bool _hasInitializedPage = false;

  @override
  void initState() {
    super.initState();
    _reverse = appdata.settings["reverseChapterOrder"] ?? false;
    if (widget.chapters.isGrouped && widget.history?.group != null) {
      _groupIndex = (widget.history!.group! - 1)
          .clamp(0, math.max(0, widget.chapters.groupCount - 1));
    } else {
      _groupIndex = 0;
    }
  }

  int get _currentItemCount {
    if (widget.chapters.isGrouped) {
      return widget.chapters.getGroupByIndex(_groupIndex).length;
    }
    return widget.chapters.length;
  }

  int? _lastReadVisualIndex() {
    final h = widget.history;
    if (h == null || h.ep <= 0) return null;
    if (widget.chapters.isGrouped) {
      if (h.group != null && h.group! - 1 != _groupIndex) return null;
      final groupLen = widget.chapters.getGroupByIndex(_groupIndex).length;
      final rawIdx = (h.ep - 1).clamp(0, math.max(0, groupLen - 1)).toInt();
      return _reverse ? (groupLen - 1 - rawIdx) : rawIdx;
    }
    final rawIdx =
        (h.ep - 1).clamp(0, math.max(0, widget.chapters.length - 1)).toInt();
    return _reverse ? (widget.chapters.length - 1 - rawIdx) : rawIdx;
  }

  void _jumpToLastRead() {
    final idx = _lastReadVisualIndex();
    if (idx == null) return;
    final targetPage = (idx ~/ math.max(1, _itemsPerPage));
    setState(() {
      _page = EInkGridMetrics.clampPage(
        targetPage,
        _currentItemCount,
        _itemsPerPage,
      );
    });
  }

  void _prevPage() {
    if (_page > 0) {
      setState(() {
        _page--;
      });
    }
  }

  void _nextPage() {
    final totalPages =
        EInkGridMetrics.pageCount(_currentItemCount, _itemsPerPage);
    if (_page + 1 < totalPages) {
      setState(() {
        _page++;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final chapters = widget.chapters;
    final totalItems = _currentItemCount;
    final totalPages = EInkGridMetrics.pageCount(totalItems, _itemsPerPage);
    final currentPage = EInkGridMetrics.clampPage(_page, totalItems, _itemsPerPage);
    if (currentPage != _page) {
      _page = currentPage;
    }

    final lastReadIdx = _lastReadVisualIndex();

    return EInkPageTurnScope(
      onPrev: _prevPage,
      onNext: _nextPage,
      child: Column(
        children: [
          // Toolbar: count, order toggle, jump to last read
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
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
                Text(
                  "${"Chapters".tl} ($totalItems)",
                  style: const TextStyle(
                    fontSize: 15,
                    fontWeight: FontWeight.w600,
                  ),
                ),
                const Spacer(),
                if (lastReadIdx != null)
                  Padding(
                    padding: const EdgeInsets.only(right: 6),
                    child: OutlinedButton(
                      onPressed: _jumpToLastRead,
                      style: OutlinedButton.styleFrom(
                        minimumSize: const Size(0, 32),
                        padding: const EdgeInsets.symmetric(horizontal: 10),
                      ),
                      child: Text("Last Reading".tl, style: ts.s12),
                    ),
                  ),
                OutlinedButton.icon(
                  onPressed: () {
                    setState(() {
                      _reverse = !_reverse;
                      _page = 0;
                    });
                  },
                  style: OutlinedButton.styleFrom(
                    minimumSize: const Size(0, 32),
                    padding: const EdgeInsets.symmetric(horizontal: 10),
                  ),
                  icon: Icon(
                    _reverse ? Icons.arrow_downward : Icons.arrow_upward,
                    size: 16,
                  ),
                  label: Text(
                    _reverse ? "Descending".tl : "Ascending".tl,
                    style: ts.s12,
                  ),
                ),
              ],
            ),
          ),
          // Group selector bar if grouped chapters
          if (chapters.isGrouped && chapters.groupCount > 1)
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
                  for (var g = 0; g < chapters.groupCount; g++)
                    ChoiceChip(
                      label: Text(chapters.groups.elementAt(g)),
                      selected: g == _groupIndex,
                      showCheckmark: false,
                      selectedColor: context.colorScheme.primary,
                      labelStyle: TextStyle(
                        color: g == _groupIndex
                            ? context.colorScheme.onPrimary
                            : context.colorScheme.onSurface,
                        fontWeight: FontWeight.w600,
                      ),
                      side: BorderSide(
                        color: context.colorScheme.outline,
                        width: 1.0,
                      ),
                      onSelected: (_) {
                        if (g == _groupIndex) return;
                        setState(() {
                          _groupIndex = g;
                          _page = 0;
                          _hasInitializedPage = true;
                        });
                      },
                    ),
                ],
              ),
            ),
          // Non-scrolling chapter grid
          Expanded(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final gridWidth = math.max(1.0, constraints.maxWidth - 16);
                final gridHeight = math.max(1.0, constraints.maxHeight - 8);
                final metrics = EInkGridMetrics.forFixedHeightGrid(
                  width: gridWidth,
                  height: gridHeight,
                  maxCrossAxisExtent: 250,
                  itemHeight: 48,
                );
                if (_itemsPerPage != metrics.itemsPerPage ||
                    !_hasInitializedPage) {
                  final needsPostFrame = _itemsPerPage != metrics.itemsPerPage;
                  _itemsPerPage = metrics.itemsPerPage;
                  if (!_hasInitializedPage) {
                    _hasInitializedPage = true;
                    if (lastReadIdx != null) {
                      _page = EInkGridMetrics.clampPage(
                        lastReadIdx ~/ math.max(1, _itemsPerPage),
                        totalItems,
                        _itemsPerPage,
                      );
                    }
                  }
                  if (needsPostFrame) {
                    WidgetsBinding.instance.addPostFrameCallback((_) {
                      if (mounted) setState(() {});
                    });
                  }
                }

                if (totalItems == 0) {
                  return Center(child: Text("Empty".tl, style: ts.s16));
                }

                final (start, end) = EInkGridMetrics.sliceRange(
                  _page,
                  totalItems,
                  _itemsPerPage,
                );

                return Padding(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 8,
                    vertical: 4,
                  ),
                  child: GridView.builder(
                    primary: false,
                    physics: const NeverScrollableScrollPhysics(),
                    padding: EdgeInsets.zero,
                    itemCount: end - start,
                    gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                      crossAxisCount: metrics.crossAxisCount,
                      mainAxisExtent: metrics.itemHeight,
                    ),
                    itemBuilder: (context, localIdx) {
                      final visualIdx = start + localIdx;
                      return _buildChapterTile(context, visualIdx);
                    },
                  ),
                );
              },
            ),
          ),
          EInkPageBar(
            pageLabel: "${_page + 1} / $totalPages",
            canPrev: _page > 0,
            canNext: _page + 1 < totalPages,
            onPrev: _prevPage,
            onNext: _nextPage,
            onTapPage: totalPages > 1
                ? () => showEInkJumpPageDialog(
                      context: context,
                      currentPage: _page + 1,
                      maxPage: totalPages,
                      onJump: (target) {
                        setState(() {
                          _page = (target - 1).clamp(0, totalPages - 1);
                        });
                      },
                    )
                : null,
          ),
        ],
      ),
    );
  }

  Widget _buildChapterTile(BuildContext context, int visualIdx) {
    final chapters = widget.chapters;
    final history = widget.history;
    String title;
    int chapterOneBased;
    bool visited = false;
    bool isLastRead = false;

    if (chapters.isGrouped) {
      final group = chapters.getGroupByIndex(_groupIndex);
      final i = _reverse ? (group.length - 1 - visualIdx) : visualIdx;
      final key = group.keys.elementAt(i);
      title = group[key]!;
      var offset = 0;
      for (var j = 0; j < chapters.groupCount; j++) {
        if (j == _groupIndex) {
          offset += i;
          break;
        }
        offset += chapters.getGroupByIndex(j).length;
      }
      chapterOneBased = offset + 1;
      final rawIndex = chapterOneBased.toString();
      final groupedIndex = "${_groupIndex + 1}-${i + 1}";
      if (history != null) {
        visited = history.readEpisode.contains(groupedIndex) ||
            history.readEpisode.contains(rawIndex);
        isLastRead = history.group == _groupIndex + 1 && history.ep == i + 1;
      }
    } else {
      final i = _reverse ? (chapters.length - 1 - visualIdx) : visualIdx;
      final key = chapters.ids.elementAt(i);
      title = chapters[key]!;
      chapterOneBased = i + 1;
      if (history != null) {
        visited = history.readEpisode.contains(chapterOneBased.toString()) || history.readEpisode.contains(chapterOneBased);
        isLastRead = history.ep == chapterOneBased;
      }
    }

    final cs = context.colorScheme;
    return Padding(
      padding: const EdgeInsets.all(4),
      child: Material(
        color: isLastRead
            ? cs.primary
            : (visited ? cs.surface : cs.surfaceContainerLow),
        shape: RoundedRectangleBorder(
          borderRadius: BorderRadius.circular(10),
          side: BorderSide(
            color: isLastRead
                ? cs.primary
                : (visited ? cs.outlineVariant : cs.outline),
            width: isLastRead ? 2.0 : 1.0,
          ),
        ),
        child: InkWell(
          onTap: () => widget.onSelectChapter(chapterOneBased),
          borderRadius: BorderRadius.circular(10),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 8),
            child: Center(
              child: Text(
                title,
                maxLines: 1,
                textAlign: TextAlign.center,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  fontWeight: isLastRead ? FontWeight.bold : FontWeight.w500,
                  color: isLastRead
                      ? cs.onPrimary
                      : (visited ? cs.outlineVariant : cs.onSurface),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

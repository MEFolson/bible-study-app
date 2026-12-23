import 'dart:async';
import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:scrollable_positioned_list/scrollable_positioned_list.dart';

import '../audio/audio_controller.dart';
import '../audio/audio_player_bar.dart';
import '../data/bible_repository.dart';
import '../data/models.dart';
import '../data/user_repository.dart';
import '../lexicon/word_panel.dart';
import '../notes/notes_panel.dart';
import '../search/search_repository.dart';
import '../search/search_screen.dart';
import '../settings/credits_dialog.dart';
import '../settings/launch_options.dart';
import 'book_picker.dart';
import 'chapter_nav.dart';
import 'crossref_panel.dart';
import 'passage_row.dart';
import 'version_groups.dart';
import 'version_picker_sheet.dart';

class ReaderScreen extends StatefulWidget {
  final BibleRepository bible;
  final UserRepository user;
  final LaunchOptions options;
  const ReaderScreen({
    super.key,
    required this.bible,
    required this.user,
    required this.options,
  });
  @override
  State<ReaderScreen> createState() => _ReaderScreenState();
}

class _ReaderScreenState extends State<ReaderScreen>
    with SingleTickerProviderStateMixin {
  BibleRepository get bible => widget.bible;
  UserRepository get user => widget.user;

  final _scaffold = GlobalKey<ScaffoldState>();
  late final TabController _tabs = TabController(length: 3, vsync: this);
  ItemScrollController _scroll = ItemScrollController();

  late Book book;
  int chapter = 1;
  int? focusVerse;
  late Version english;
  late String otOriginal; // Hebrew OT, or a Greek Septuagint text used as the original column
  late String ntOriginal; // a Greek New Testament text
  late String dcOriginal;
  bool showLxx = false;
  String lxxCode = 'grcbrent';
  double fontSize = 18;
  List<String> favourites = [];
  bool compareMode = false;
  List<String> compareCodes = [];
  String? _swipeCode;

  List<PassageRow> rows = [];
  Word? selectedWord;
  Version? selectedWordVersion;
  int? selectedVerse;
  Set<int> noted = {};
  late final AudioController audio = AudioController(user: user);
  int? _lastAudioVerse;
  bool _audioNavigating = false;

  @override
  void initState() {
    super.initState();
    final o = widget.options;
    final englishCode =
        o.english ??
        user.get('english') ??
        (bible.versionByCode.containsKey('engbsb') ? 'engbsb' : 'eng-kjv2006');
    english =
        bible.versionByCode[englishCode] ??
        bible.versionByCode['engbsb'] ??
        bible.versionByCode['eng-kjv2006']!;
    otOriginal = _known(user.get('ot_original')) ?? 'tahot';
    ntOriginal = _known(user.get('nt_original')) ?? 'tagnt';
    dcOriginal = _known(user.get('dc_original')) ?? 'grcbrent';
    final requested = _known(o.original);
    if (requested != null) {
      final g = groupForVersion(bible.versionByCode[requested]!, bible);
      if (g == VersionGroup.greekNt) ntOriginal = requested;
      if (g == VersionGroup.hebrewOt || g == VersionGroup.greekOt) {
        otOriginal = requested;
      }
    }
    showLxx = o.lxx || user.get('show_lxx') == '1';
    lxxCode = _known(user.get('lxx')) ?? 'grcbrent';
    favourites = parseFavourites(user.get('favourites'), bible.versionByCode);
    compareMode = user.get('compare') == '1';
    final seenCompare = <String>{};
    compareCodes = [
      for (final part in (user.get('compare_versions') ?? '').split(','))
        if (bible.versionByCode.containsKey(part.trim()) &&
            seenCompare.add(part.trim()))
          part.trim(),
    ];
    fontSize =
        double.tryParse(user.get('font_size') ?? '') ??
        ((Platform.isAndroid || Platform.isIOS) ? 16 : 18);
    audio.restoreSettings();
    audio.loadCurrent = () async => _audioRequest();
    audio.stepChapter = _stepAudioChapter;
    audio.peekChapter = _peekAudioChapter;
    audio.addListener(_onAudioChanged);
    book =
        bible.bookByCode[o.gotoBook ?? user.get('book') ?? 'GEN'] ??
        bible.books.first;
    chapter = o.gotoChapter ?? int.tryParse(user.get('chapter') ?? '') ?? 1;
    focusVerse = o.gotoVerse;
    _load();
    if (o.word != null && focusVerse != null) {
      final r = rows.where((r) => r.verse == focusVerse).firstOrNull;
      final ws = r?.original?.words;
      if (ws != null && o.word! >= 1 && o.word! <= ws.length) {
        selectedWord = ws[o.word! - 1];
        selectedWordVersion = originalVersion;
        selectedVerse = focusVerse;
      }
    }
    if (o.panel != null || o.word != null) {
      selectedVerse ??= focusVerse;
      _tabs.index = switch (o.panel) {
        'xref' => 1,
        'notes' => 2,
        _ => 0,
      };
    }
    if (o.dialog != null) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (o.dialog == 'books') {
          showDialog(
            context: context,
            builder: (_) =>
                BookPicker(bible: bible, english: english, current: book),
          );
        }
        if (o.dialog == 'credits') {
          showDialog(
            context: context,
            builder: (_) => CreditsDialog(bible: bible, user: user),
          );
        }
      });
    }
    if (o.search != null) {
      WidgetsBinding.instance.addPostFrameCallback(
        (_) => _openSearch(initialQuery: o.search!),
      );
    }
    if (o.screenshot != null) _scheduleScreenshot(o.screenshot!);
  }

  String? _known(String? v) =>
      v != null && bible.versionByCode.containsKey(v) ? v : null;

  Version? get originalVersion {
    if (book.isNT) return bible.versionByCode[ntOriginal];
    if (book.isOT) return bible.versionByCode[otOriginal];
    // Deuterocanon: the Septuagint is the original language witness held in the database.
    return bible.versionByCode[dcOriginal] ?? bible.versionByCode['grcbrent'];
  }

  Version? get lxxVersion => book.isOT && showLxx && otOriginal == 'tahot'
      ? bible.versionByCode[lxxCode]
      : null;

  void _load() {
    final max = bible.chapterCount(book, english);
    if (max > 0 && chapter > max) chapter = max;
    if (chapter < 1) chapter = 1;
    if (compareMode) _ensureCompare();
    rows = bible.passage(
      book: book.id,
      chapter: chapter,
      english: english,
      original: compareMode ? null : originalVersion,
      septuagint: compareMode ? null : lxxVersion,
      columns: compareMode
          ? [for (final c in compareCodes) bible.versionByCode[c]!]
          : null,
    );
    noted = user.versesWithNotes(book.code, chapter);
    _scroll = ItemScrollController();
    user.set('book', book.code);
    user.set('chapter', '$chapter');
  }

  void goTo(Book b, int c, {int? verse}) {
    if (_scaffold.currentState?.isEndDrawerOpen ?? false) {
      Navigator.of(context).pop();
    }
    if (!_audioNavigating && audio.isActive) {
      audio.stop();
    }
    setState(() {
      book = b;
      chapter = c;
      focusVerse = verse;
      selectedVerse = verse;
      selectedWord = null;
      _load();
    });
  }

  List<int> _readableChapterCounts(Version version) {
    final owned = bible.booksOf(version);
    return [
      for (final b in bible.books)
        if (owned.contains(b.id)) bible.chapterCount(b, version) else 0,
    ];
  }

  ChapterRef? _chapterStep(int delta, {Version? version}) {
    final v = version ?? english;
    return stepChapterRef(
      chapterCounts: _readableChapterCounts(v),
      bookIndex: bible.books.indexOf(book),
      chapter: chapter,
      delta: delta,
    );
  }

  void _step(int delta) {
    final next = _chapterStep(delta);
    if (next == null) return;
    goTo(bible.books[next.bookIndex], next.chapter);
  }

  void _scheduleScreenshot(String path) {
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      await Future.delayed(const Duration(milliseconds: 2500));
      final boundary =
          screenshotKey.currentContext!.findRenderObject()
              as RenderRepaintBoundary;
      final image = await boundary.toImage(
        pixelRatio: widget.options.pixelRatio,
      );
      final bytes = await image.toByteData(format: ui.ImageByteFormat.png);
      await File(path).writeAsBytes(bytes!.buffer.asUint8List());
      stdout.writeln('screenshot written: $path');
      exit(0);
    });
  }

  @override
  Widget build(BuildContext context) {
    final orig = originalVersion;
    final lxx = lxxVersion;
    final initialIndex = focusVerse == null
        ? 0
        : rows
              .indexWhere((r) => r.verse == focusVerse)
              .clamp(0, rows.isEmpty ? 0 : rows.length - 1);
    final narrow = MediaQuery.sizeOf(context).width < 900;
    return Scaffold(
      key: _scaffold,
      endDrawer: narrow
          ? Drawer(
              width: MediaQuery.sizeOf(context).width * 0.92 > 440
                  ? 440
                  : MediaQuery.sizeOf(context).width * 0.92,
              child: SafeArea(child: _sidePanel()),
            )
          : null,
      appBar: AppBar(
        titleSpacing: 8,
        actions: [
          IconButton(
            key: const Key('reader.listen'),
            tooltip: 'Listen',
            icon: Icon(
              audio.status == AudioStatus.playing
                  ? Icons.pause_circle_outline
                  : Icons.play_circle_outline,
            ),
            onPressed: _toggleListen,
          ),
          IconButton(
            key: const Key('reader.search'),
            tooltip: 'Search',
            icon: const Icon(Icons.search),
            onPressed: () => _openSearch(),
          ),
          const SizedBox(width: 4),
        ],
        title: Row(
          children: [
            IconButton(
              tooltip: 'Previous chapter',
              icon: const Icon(Icons.chevron_left),
              onPressed: () => _step(-1),
            ),
            TextButton.icon(
              icon: const Icon(Icons.menu_book),
              label: Text(
                '${book.name} $chapter',
                style: const TextStyle(fontSize: 20),
              ),
              onPressed: () async {
                final pick = await showDialog<(Book, int)>(
                  context: context,
                  builder: (_) =>
                      BookPicker(bible: bible, english: english, current: book),
                );
                if (pick != null) goTo(pick.$1, pick.$2);
              },
            ),
            IconButton(
              tooltip: 'Next chapter',
              icon: const Icon(Icons.chevron_right),
              onPressed: () => _step(1),
            ),
          ],
        ),
      ),
      bottomNavigationBar: audio.visible
          ? AudioPlayerBar(
              audio: audio,
              onOpenSettings: () => showAudioSettingsSheet(
                context: context,
                audio: audio,
                bsbActive: english.code == 'engbsb',
                versionCode: english.code,
              ),
            )
          : null,
      body: Row(
        children: [
          Expanded(
            child: Column(
              children: [
                _versionBar(orig, lxx),
                if (_showsVulgate(orig, lxx))
                  Padding(
                    key: const Key('vulgate-numbering-note'),
                    padding: const EdgeInsets.fromLTRB(12, 2, 12, 6),
                    child: Text(
                      vulgateNumberingNote,
                      style: TextStyle(
                        fontSize: 12,
                        color: Theme.of(context).colorScheme.onSurfaceVariant,
                      ),
                    ),
                  ),
                if (!narrow) _headers(orig, lxx),
                if (!narrow) const Divider(height: 1),
                Expanded(
                  child: _SwipeVersions(
                    key: const Key('reader-passage'),
                    onSwipe: _cycleFavourite,
                    child: rows.isEmpty
                        ? const Center(
                            child: Text(
                              'No text for this chapter in the chosen versions.',
                            ),
                          )
                        : ScrollablePositionedList.builder(
                            key: ValueKey(
                              '${book.code}.$chapter.${english.code}.${orig?.code}.${lxx?.code}.${compareCodes.join("+")}.$compareMode.$fontSize',
                            ),
                            itemScrollController: _scroll,
                            initialScrollIndex: initialIndex,
                            itemCount: rows.length,
                            itemBuilder: (context, i) {
                              final cols = _columnsFor(rows[i], orig, lxx);
                              return PassageRowView(
                                row: rows[i],
                                columns: cols,
                                fontSize: fontSize,
                                stacked: narrow,
                                selected: rows[i].verse == selectedVerse,
                                hasNote: noted.contains(rows[i].verse),
                                audioActive:
                                    rows[i].verse == audio.currentVerse,
                                selectedWordId: selectedWord?.id,
                                onVerseTap: () => setState(() {
                                  selectedVerse = rows[i].verse;
                                  if (_tabs.index == 0) _tabs.index = 1;
                                  if (narrow) {
                                    _scaffold.currentState?.openEndDrawer();
                                  }
                                }),
                                onVerseLongPress: () =>
                                    _listenFrom(rows[i].verse),
                                onXrefTap: () => setState(() {
                                  selectedVerse = rows[i].verse;
                                  _tabs.index = 1;
                                  if (narrow) {
                                    _scaffold.currentState?.openEndDrawer();
                                  }
                                }),
                                onWordTap: (w) => setState(() {
                                  selectedWord = w;
                                  selectedWordVersion = cols
                                      .where((c) => c.cell?.words != null)
                                      .map((c) => c.version)
                                      .firstOrNull;
                                  selectedWordVersion ??= orig;
                                  selectedVerse = rows[i].verse;
                                  _tabs.index = 0;
                                  if (narrow) {
                                    _scaffold.currentState?.openEndDrawer();
                                  }
                                }),
                              );
                            },
                          ),
                  ),
                ),
              ],
            ),
          ),
          if (!narrow) ...[
            const VerticalDivider(width: 1),
            SizedBox(width: 400, child: _sidePanel()),
          ],
        ],
      ),
    );
  }

  late final SearchRepository _search = SearchRepository(bible);

  /// Opens the search screen and, when a verse is tapped, shows it in the reader in the text
  /// it was found in.
  Future<void> _openSearch({String initialQuery = ''}) async {
    final hit = await Navigator.of(context).push<SearchHit>(
      MaterialPageRoute(
        builder: (_) => SearchScreen(
          search: _search,
          initial: english,
          initialQuery: initialQuery,
        ),
      ),
    );
    if (hit == null || !mounted) return;
    final v = hit.version;
    final g = groupForVersion(v, bible);
    if (g == VersionGroup.english && v.hasText && v.id != english.id) {
      _setReading(v);
    } else if (hit.book.isOT && g == VersionGroup.hebrewOt) {
      otOriginal = v.code;
      user.set('ot_original', v.code);
    } else if (hit.book.isOT && g == VersionGroup.greekOt) {
      if (otOriginal == 'tahot') {
        showLxx = true;
        lxxCode = v.code;
        user.set('show_lxx', '1');
        user.set('lxx', v.code);
      } else {
        otOriginal = v.code;
        user.set('ot_original', v.code);
      }
    } else if (hit.book.isNT && g == VersionGroup.greekNt) {
      ntOriginal = v.code;
      user.set('nt_original', v.code);
    } else if (v.hasText) {
      _setReading(v);
    }
    if (compareMode && !compareCodes.contains(v.code)) {
      compareCodes = [...compareCodes, v.code];
      _persistCompare();
    }
    goTo(hit.book, hit.ref.chapter, verse: hit.ref.verse);
  }

  void _font(double d) => setState(() {
    fontSize = (fontSize + d).clamp(12, 32);
    user.set('font_size', '$fontSize');
  });

  List<Version> get _compareVersions => [
    for (final c in compareCodes) bible.versionByCode[c]!,
  ];

  void _ensureCompare() {
    if (compareCodes.length >= 2) return;
    final seen = <String>{};
    final seed = <String>[
      if (originalVersion != null) originalVersion!.code,
      if (lxxVersion != null) lxxVersion!.code,
      english.code,
    ];
    compareCodes = [
      for (final c in seed)
        if (seen.add(c)) c,
    ];
    if (compareCodes.length < 2) {
      for (final v in bible.versions.where((v) => v.hasText || v.hasWords)) {
        if (seen.add(v.code)) compareCodes.add(v.code);
        if (compareCodes.length >= 2) break;
      }
    }
    _persistCompare();
  }

  void _persistCompare() {
    user.set('compare', compareMode ? '1' : '0');
    user.set('compare_versions', compareCodes.join(','));
  }

  void _setReading(Version v) {
    english = v;
    user.set('english', v.code);
    _swipeCode = v.code;
  }

  void _setOriginal(Version v) {
    if (book.isNT) {
      ntOriginal = v.code;
      user.set('nt_original', v.code);
    } else if (book.isOT) {
      otOriginal = v.code;
      user.set('ot_original', v.code);
    } else {
      dcOriginal = v.code;
      user.set('dc_original', v.code);
    }
    _swipeCode = v.code;
  }

  List<VerseColumn> _columnsFor(PassageRow row, Version? orig, Version? lxx) {
    if (compareMode) {
      final versions = _compareVersions;
      return [
        for (var i = 0; i < versions.length; i++)
          VerseColumn(
            versions[i],
            i < row.columns.length ? row.columns[i] : null,
            showXrefs: i == versions.length - 1,
          ),
      ];
    }
    return [
      if (orig != null) VerseColumn(orig, row.original),
      if (lxx != null) VerseColumn(lxx, row.septuagint),
      VerseColumn(english, row.english, showXrefs: true),
    ];
  }

  List<Version> _headerVersions(Version? orig, Version? lxx) =>
      compareMode ? _compareVersions : [?orig, ?lxx, english];

  bool _showsVulgate(Version? orig, Version? lxx) =>
      _headerVersions(orig, lxx).any((v) => bible.scheme(v) == 'Vulgate');

  void _cycleFavourite(int delta) {
    final usable = [
      for (final code in favourites)
        if (bible.versionByCode[code] != null &&
            bible.booksOf(bible.versionByCode[code]!).contains(book.id) &&
            (compareMode || bible.versionByCode[code]!.hasText))
          code,
    ];
    if (usable.length < 2) return;
    if (compareMode) {
      final current = _swipeCode ?? compareCodes.first;
      final slot = compareCodes.indexOf(current);
      final at = slot < 0 ? 0 : slot;
      final next = nextFavourite(
        usable,
        current,
        delta,
        skip: compareCodes.where((c) => c != compareCodes[at]).toSet(),
      );
      if (next == null) return;
      setState(() {
        compareCodes = placeCompare(compareCodes, at, next);
        _swipeCode = next;
        _persistCompare();
        selectedWord = null;
        _load();
      });
      _announce(next);
      return;
    }
    final current = _swipeCode ?? english.code;
    final next = nextFavourite(usable, current, delta);
    if (next == null) return;
    setState(() {
      _setReading(bible.versionByCode[next]!);
      selectedWord = null;
      _load();
    });
    _announce(next);
  }

  void _announce(String code) {
    final name = bible.versionByCode[code]?.name ?? code;
    ScaffoldMessenger.of(context)
      ..hideCurrentSnackBar()
      ..showSnackBar(
        SnackBar(
          content: Text(name),
          duration: const Duration(milliseconds: 900),
        ),
      );
  }

  Future<void> _openPicker({
    required String? selected,
    required ValueChanged<Version> onChosen,
    bool textOnly = false,
  }) async {
    final entries = [
      for (final v in bible.versions.where(
        (v) => textOnly ? v.hasText : (v.hasText || v.hasWords),
      ))
        VersionEntry(
          v,
          groupForVersion(v, bible),
          bible.booksOf(v).contains(book.id),
        ),
    ];
    if (!mounted) return;
    await showModalBottomSheet<void>(
      context: context,
      isScrollControlled: true,
      showDragHandle: true,
      builder: (ctx) => VersionPickerSheet(
        entries: entries,
        selectedCode: selected,
        favourites: favourites,
        onSelect: (code) {
          Navigator.pop(ctx);
          final v = bible.versionByCode[code];
          if (v == null) return;
          setState(() {
            onChosen(v);
            selectedWord = null;
            _load();
          });
        },
        onFavouritesChanged: (next) {
          favourites = next;
          user.set('favourites', next.join(','));
        },
      ),
    );
  }

  Widget _chip(Version v, {required String slot}) {
    return ActionChip(
      key: Key('version-chip-$slot-${v.code}'),
      visualDensity: VisualDensity.compact,
      label: Text(shortVersion(v)),
      tooltip: v.name,
      onPressed: () => _openPicker(
        selected: v.code,
        textOnly: slot == 'reading',
        onChosen: (picked) {
          _swipeCode = picked.code;
          if (compareMode) {
            final i = compareCodes.indexOf(v.code);
            if (i >= 0) {
              compareCodes = placeCompare(compareCodes, i, picked.code);
            }
            _persistCompare();
          } else if (slot == 'original') {
            _setOriginal(picked);
          } else if (slot == 'lxx') {
            lxxCode = picked.code;
            user.set('lxx', picked.code);
          } else {
            _setReading(picked);
          }
        },
      ),
    );
  }

  Widget _versionBar(Version? orig, Version? lxx) {
    final chips = <Widget>[
      if (!compareMode) ...[
        if (orig != null) _chip(orig, slot: 'original'),
        if (book.isOT && otOriginal == 'tahot')
          FilterChip(
            key: const Key('version-lxx-toggle'),
            visualDensity: VisualDensity.compact,
            label: Text(showLxx ? 'LXX on' : 'LXX'),
            selected: showLxx,
            onSelected: (s) => setState(() {
              showLxx = s;
              user.set('show_lxx', s ? '1' : '0');
              _load();
            }),
          ),
        if (lxx != null) _chip(lxx, slot: 'lxx'),
        _chip(english, slot: 'reading'),
      ] else ...[
        for (final v in _compareVersions)
          InputChip(
            key: Key('version-chip-compare-${v.code}'),
            visualDensity: VisualDensity.compact,
            label: Text(shortVersion(v)),
            tooltip: v.name,
            onPressed: () => _openPicker(
              selected: v.code,
              onChosen: (picked) {
                final i = compareCodes.indexOf(v.code);
                if (i >= 0) {
                  compareCodes = placeCompare(compareCodes, i, picked.code);
                }
                _swipeCode = picked.code;
                _persistCompare();
              },
            ),
            onDeleted: compareCodes.length > 2
                ? () => setState(() {
                    compareCodes.remove(v.code);
                    _persistCompare();
                    selectedWord = null;
                    _load();
                  })
                : null,
          ),
        ActionChip(
          key: const Key('version-add'),
          visualDensity: VisualDensity.compact,
          avatar: const Icon(Icons.add, size: 18),
          label: const Text('Add'),
          onPressed: () => _openPicker(
            selected: null,
            onChosen: (picked) {
              if (!compareCodes.contains(picked.code)) {
                compareCodes = [...compareCodes, picked.code];
              }
              _swipeCode = picked.code;
              _persistCompare();
            },
          ),
        ),
      ],
      ActionChip(
        key: const Key('version-compare-toggle'),
        visualDensity: VisualDensity.compact,
        avatar: Icon(
          compareMode ? Icons.view_agenda : Icons.view_column,
          size: 18,
        ),
        label: Text(compareMode ? 'Single' : 'Compare'),
        onPressed: () => setState(() {
          compareMode = !compareMode;
          if (compareMode) _ensureCompare();
          _persistCompare();
          selectedWord = null;
          _load();
        }),
      ),
      IconButton(
        tooltip: 'Smaller text',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.text_decrease),
        onPressed: () => _font(-1),
      ),
      IconButton(
        tooltip: 'Larger text',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.text_increase),
        onPressed: () => _font(1),
      ),
      IconButton(
        tooltip: 'Sources and licences',
        visualDensity: VisualDensity.compact,
        icon: const Icon(Icons.info_outline),
        onPressed: () => showDialog(
          context: context,
          builder: (_) => CreditsDialog(bible: bible, user: user),
        ),
      ),
    ];
    return Material(
      key: const Key('version-bar'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Padding(
        padding: const EdgeInsets.fromLTRB(8, 4, 8, 4),
        child: Wrap(
          spacing: 6,
          runSpacing: 4,
          crossAxisAlignment: WrapCrossAlignment.center,
          children: chips,
        ),
      ),
    );
  }

  Widget _headers(Version? orig, Version? lxx) {
    Widget h(String t, {String? note, TextAlign align = TextAlign.left}) =>
        Expanded(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(12, 8, 12, 6),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Text(
                  t,
                  textAlign: align,
                  style: const TextStyle(fontWeight: FontWeight.bold),
                ),
                if (note != null)
                  Text(
                    note,
                    textAlign: align,
                    style: const TextStyle(fontSize: 11, color: Colors.black54),
                  ),
              ],
            ),
          ),
        );
    String? noteFor(Version v, {required bool lxxColumn}) {
      if (lxxColumn) {
        return 'Septuagint numbering, not realigned: in Psalms and some other books it differs from the Hebrew and English.';
      }
      if (v.code == 'tahot') {
        return 'Right to left. Verse rows follow the English (KJV) numbers; the Hebrew number is shown where it differs.';
      }
      if (v.code == 'tagnt') {
        return 'Words in NA28, from the TAGNT tagged text. Tap a word for its lexicon entry.';
      }
      if (v.scheme == 'LXX') {
        return 'Septuagint numbering, which differs from the English in places (for example most Psalms).';
      }
      if (bible.scheme(v) == 'Hebrew') {
        return 'Hebrew numbering in this edition, placed in rows by KJV number.';
      }
      if (bible.scheme(v) == 'Vulgate') return vulgateNumberingNote;
      if (bible.scheme(v) == 'KJV') return null;
      return '${bible.scheme(v)} numbering, not realigned.';
    }

    final versions = _headerVersions(orig, lxx);
    return Container(
      key: const Key('reader-headers'),
      color: Theme.of(context).colorScheme.surfaceContainerLow,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const SizedBox(width: 52),
          for (final v in versions)
            h(
              v.name,
              note: noteFor(
                v,
                lxxColumn: !compareMode && lxx != null && v.code == lxx.code,
              ),
              align: v.rtl ? TextAlign.right : TextAlign.left,
            ),
        ],
      ),
    );
  }

  Widget _sidePanel() {
    final ref = selectedVerse == null
        ? null
        : Ref(book.id, chapter, selectedVerse!);
    return Column(
      children: [
        TabBar(
          controller: _tabs,
          tabs: const [
            Tab(text: 'Word'),
            Tab(text: 'Cross references'),
            Tab(text: 'Notes'),
          ],
        ),
        Expanded(
          child: TabBarView(
            controller: _tabs,
            children: [
              WordPanel(
                bible: bible,
                word: selectedWord,
                version: selectedWordVersion,
              ),
              CrossRefPanel(
                bible: bible,
                from: ref,
                english: english,
                onOpen: (r) =>
                    goTo(bible.bookById[r.book]!, r.chapter, verse: r.verse),
              ),
              NotesPanel(
                key: ValueKey('notes.${book.code}.$chapter.$selectedVerse'),
                user: user,
                book: book,
                chapter: chapter,
                verse: selectedVerse,
                onSaved: () => setState(
                  () => noted = user.versesWithNotes(book.code, chapter),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Version? _audioVersion() {
    if (english.language == 'eng') return english;
    if (compareMode) {
      for (final code in compareCodes) {
        final v = bible.versionByCode[code];
        if (v != null && v.language == 'eng' && v.hasText) return v;
      }
    }
    final saved = user.get('english');
    final fallback = saved == null ? null : bible.versionByCode[saved];
    if (fallback != null && fallback.language == 'eng' && fallback.hasText) {
      return fallback;
    }
    return bible.versionByCode['engbsb'] ?? bible.versionByCode['eng-kjv2006'];
  }

  AudioChapterRequest? _audioRequest({
    int? startVerse,
    Book? atBook,
    int? atChapter,
  }) {
    final version = _audioVersion();
    final targetBook = atBook ?? book;
    final targetChapter = atChapter ?? chapter;
    if (version == null) {
      return AudioChapterRequest(
        versionCode: english.code,
        versionName: english.name,
        language: english.language,
        bookCode: targetBook.code,
        bookName: targetBook.name,
        chapter: targetChapter,
        startVerse: startVerse ?? focusVerse ?? 1,
        verses: const [],
        englishAvailable: false,
      );
    }
    final cells = bible.textCells(version, targetBook.id, targetChapter);
    final verses = [
      for (final entry in cells.entries)
        if ((entry.value.text ?? '').trim().isNotEmpty)
          SpokenVerse(entry.key, entry.value.text!),
    ]..sort((a, b) => a.verse.compareTo(b.verse));
    return AudioChapterRequest(
      versionCode: version.code,
      versionName: version.name,
      language: version.language,
      bookCode: targetBook.code,
      bookName: targetBook.name,
      chapter: targetChapter,
      startVerse: startVerse ?? selectedVerse ?? focusVerse ?? 1,
      verses: verses,
      englishAvailable: true,
    );
  }

  AudioChapterRequest? _audioRequestAt(ChapterRef ref) {
    final target = bible.books[ref.bookIndex];
    final request = _audioRequest(
      startVerse: 1,
      atBook: target,
      atChapter: ref.chapter,
    );
    if (request == null || request.verses.isEmpty) return null;
    return request;
  }

  Future<AudioChapterRequest?> _peekAudioChapter(int delta) async {
    final version = _audioVersion() ?? english;
    var ref = _chapterStep(delta, version: version);
    var hops = 0;
    while (ref != null && hops < bible.books.length + 2) {
      final request = _audioRequestAt(ref);
      if (request != null) return request;
      ref = stepChapterRef(
        chapterCounts: _readableChapterCounts(version),
        bookIndex: ref.bookIndex,
        chapter: ref.chapter,
        delta: delta < 0 ? -1 : 1,
      );
      hops += 1;
    }
    return null;
  }

  Future<AudioChapterRequest?> _stepAudioChapter(int delta) async {
    final next = await _peekAudioChapter(delta);
    if (next == null) return null;
    final target = bible.bookByCode[next.bookCode];
    if (target == null) return null;
    _audioNavigating = true;
    goTo(target, next.chapter);
    _audioNavigating = false;
    return next;
  }

  Future<void> _toggleListen() async {
    if (audio.status == AudioStatus.playing) {
      await audio.pause();
      return;
    }
    if (audio.status == AudioStatus.paused) {
      await audio.resume();
      return;
    }
    await audio.playCurrent(startVerse: selectedVerse ?? focusVerse);
  }

  Future<void> _listenFrom(int verse) async {
    setState(() => selectedVerse = verse);
    await audio.playCurrent(startVerse: verse);
  }

  void _onAudioChanged() {
    if (!mounted) return;
    setState(() {});
    final verse = audio.currentVerse;
    if (verse == null || verse == _lastAudioVerse) return;
    _lastAudioVerse = verse;
    final index = rows.indexWhere((r) => r.verse == verse);
    if (index < 0 || !_scroll.isAttached) return;
    _scroll.scrollTo(
      index: index,
      duration: const Duration(milliseconds: 280),
      curve: Curves.easeInOut,
      alignment: 0.15,
    );
  }

  @override
  void dispose() {
    audio.removeListener(_onAudioChanged);
    audio.dispose();
    _tabs.dispose();
    super.dispose();
  }
}

/// Horizontal swipe changes the favourite version. Vertical movement still scrolls.
class _SwipeVersions extends StatefulWidget {
  final Widget child;
  final ValueChanged<int> onSwipe;
  const _SwipeVersions({super.key, required this.child, required this.onSwipe});

  @override
  State<_SwipeVersions> createState() => _SwipeVersionsState();
}

class _SwipeVersionsState extends State<_SwipeVersions> {
  Offset? _start;

  @override
  Widget build(BuildContext context) {
    return Listener(
      behavior: HitTestBehavior.translucent,
      onPointerDown: (e) => _start = e.position,
      onPointerUp: (e) {
        final start = _start;
        _start = null;
        if (start == null) return;
        final d = e.position - start;
        if (d.dx.abs() < 72 || d.dx.abs() < d.dy.abs() * 1.5) return;
        widget.onSwipe(d.dx < 0 ? 1 : -1);
      },
      child: widget.child,
    );
  }
}

import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../data/bible_repository.dart';
import '../data/models.dart';

/// How many chapter buttons fit in [width] without shrinking below [minCell].
///
/// The old picker always used 12 columns. On a narrow phone that left each
/// [OutlinedButton] only a few pixels wide, so Material padding consumed the
/// whole cell and the chapter numbers disappeared.
int chapterPickerColumnCount({
  required double width,
  required double minCell,
  double spacing = 8,
  int maxColumns = 12,
}) {
  if (!width.isFinite || width <= 0 || minCell <= 0) return 1;
  final columns = ((width + spacing) / (minCell + spacing)).floor();
  if (columns < 1) return 1;
  if (columns > maxColumns) return maxColumns;
  return columns;
}

/// Minimum chapter-cell edge so 1–3 digit numbers stay readable and tappable.
double chapterPickerMinCell(TextScaler scaler) {
  final font = scaler.scale(16);
  // Three digits plus padding, and never below a 48px tap target.
  return math.max(48.0, font * 2.6 + 8);
}

/// Whole canon: Old Testament, New Testament, and the deuterocanonical books held in the database.
class BookPicker extends StatefulWidget {
  final BibleRepository bible;
  final Version english;
  final Book current;
  const BookPicker({
    super.key,
    required this.bible,
    required this.english,
    required this.current,
  });
  @override
  State<BookPicker> createState() => _BookPickerState();
}

class _BookPickerState extends State<BookPicker> {
  Book? book;

  @override
  Widget build(BuildContext context) {
    final bible = widget.bible;
    final b = book;
    final media = MediaQuery.sizeOf(context);
    final compact = media.width < 600;
    final maxHeight = math.min(640.0, math.max(280.0, media.height - 48));
    return Dialog(
      insetPadding: EdgeInsets.symmetric(
        horizontal: compact ? 12 : 40,
        vertical: compact ? 20 : 24,
      ),
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: 900, maxHeight: maxHeight),
        child: SizedBox(
          width: 900,
          height: maxHeight,
          child: Padding(
            padding: EdgeInsets.all(compact ? 12 : 16),
            child: b == null ? _books(bible) : _chapters(bible, b),
          ),
        ),
      ),
    );
  }

  Widget _books(BibleRepository bible) {
    final inEnglish = bible.booksOf(widget.english);
    Widget group(String title, String testament) {
      final list = bible.books
          .where(
            (x) =>
                x.testament == testament &&
                bible.chapterCount(x, widget.english) > 0,
          )
          .toList();
      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 8),
            child: Text(
              title,
              style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 16),
            ),
          ),
          Wrap(
            spacing: 6,
            runSpacing: 6,
            children: [
              for (final x in list)
                ActionChip(
                  label: Text(
                    x.name,
                    style: TextStyle(
                      fontWeight: x.id == widget.current.id
                          ? FontWeight.bold
                          : null,
                      color: inEnglish.contains(x.id) ? null : Colors.black45,
                    ),
                  ),
                  onPressed: () => setState(() => book = x),
                ),
            ],
          ),
        ],
      );
    }

    return ListView(
      children: [
        const Text('Choose a book', style: TextStyle(fontSize: 20)),
        Text(
          'Grey names are not in ${widget.english.name}.',
          style: const TextStyle(fontSize: 12, color: Colors.black54),
        ),
        group('Old Testament', 'OT'),
        group('New Testament', 'NT'),
        group('Deuterocanonical books', 'DC'),
      ],
    );
  }

  Widget _chapters(BibleRepository bible, Book b) {
    final n = bible.chapterCount(b, widget.english);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            IconButton(
              icon: const Icon(Icons.arrow_back),
              onPressed: () => setState(() => book = null),
            ),
            Expanded(
              child: Text(
                '${b.name}: choose a chapter',
                style: const TextStyle(fontSize: 20),
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
              ),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Expanded(
          child: LayoutBuilder(
            builder: (context, constraints) {
              const spacing = 8.0;
              final minCell = chapterPickerMinCell(
                MediaQuery.textScalerOf(context),
              );
              final columns = chapterPickerColumnCount(
                width: constraints.maxWidth,
                minCell: minCell,
                spacing: spacing,
              );
              return GridView.builder(
                key: const Key('chapter-picker-grid'),
                gridDelegate: SliverGridDelegateWithFixedCrossAxisCount(
                  crossAxisCount: columns,
                  mainAxisSpacing: spacing,
                  crossAxisSpacing: spacing,
                  childAspectRatio: 1,
                ),
                itemCount: n,
                itemBuilder: (context, index) {
                  final chapter = index + 1;
                  return _ChapterCell(
                    chapter: chapter,
                    onPressed: () => Navigator.pop(context, (b, chapter)),
                  );
                },
              );
            },
          ),
        ),
      ],
    );
  }
}

class _ChapterCell extends StatelessWidget {
  final int chapter;
  final VoidCallback onPressed;
  const _ChapterCell({required this.chapter, required this.onPressed});

  @override
  Widget build(BuildContext context) {
    final scheme = Theme.of(context).colorScheme;
    return OutlinedButton(
      key: Key('chapter-cell-$chapter'),
      onPressed: onPressed,
      style: OutlinedButton.styleFrom(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        minimumSize: Size.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
        visualDensity: VisualDensity.standard,
        foregroundColor: scheme.onSurface,
        side: BorderSide(color: scheme.outline),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
      ),
      child: FittedBox(
        fit: BoxFit.scaleDown,
        child: Text(
          '$chapter',
          textAlign: TextAlign.center,
          maxLines: 1,
          style: const TextStyle(
            fontSize: 16,
            fontWeight: FontWeight.w600,
            height: 1.1,
          ),
        ),
      ),
    );
  }
}

import 'package:flutter/material.dart';

import '../data/models.dart';
import 'version_groups.dart';

class VersionEntry {
  final Version version;
  final VersionGroup group;
  final bool coversBook;
  const VersionEntry(this.version, this.group, this.coversBook);
}

/// Bottom sheet: favourites, then versions by language group, with a filter
/// and a tick on the current choice.
class VersionPickerSheet extends StatefulWidget {
  final List<VersionEntry> entries;
  final String? selectedCode;
  final List<String> favourites;
  final ValueChanged<String> onSelect;
  final ValueChanged<List<String>> onFavouritesChanged;

  const VersionPickerSheet({
    super.key,
    required this.entries,
    required this.selectedCode,
    required this.favourites,
    required this.onSelect,
    required this.onFavouritesChanged,
  });

  @override
  State<VersionPickerSheet> createState() => _VersionPickerSheetState();
}

class _VersionPickerSheetState extends State<VersionPickerSheet> {
  final _filter = TextEditingController();
  late final List<String> _favs = List.of(widget.favourites);

  @override
  void dispose() {
    _filter.dispose();
    super.dispose();
  }

  bool _match(VersionEntry e, String q) {
    if (q.isEmpty) return true;
    final n = q.toLowerCase();
    return e.version.name.toLowerCase().contains(n) ||
        e.version.code.toLowerCase().contains(n) ||
        e.group.label.toLowerCase().contains(n) ||
        shortVersion(e.version).toLowerCase().contains(n);
  }

  void _toggle(String code) {
    setState(() {
      if (_favs.contains(code)) {
        _favs.remove(code);
      } else {
        _favs.add(code);
      }
    });
    widget.onFavouritesChanged(List.of(_favs));
  }

  @override
  Widget build(BuildContext context) {
    final q = _filter.text.trim();
    final byCode = {for (final e in widget.entries) e.version.code: e};
    final favEntries = [
      for (final code in _favs)
        if (byCode[code] != null && _match(byCode[code]!, q)) byCode[code]!,
    ];
    final sections = <VersionGroup, List<VersionEntry>>{};
    for (final e in widget.entries) {
      if (!_match(e, q)) continue;
      sections.putIfAbsent(e.group, () => []).add(e);
    }
    final children = <Widget>[];
    if (favEntries.isNotEmpty) {
      children.add(_header('Favourites'));
      for (final e in favEntries) {
        children.add(_tile(e, 'favourites'));
      }
    }
    for (final g in VersionGroup.values) {
      final list = sections[g];
      if (list == null || list.isEmpty) continue;
      children.add(_header(g.label));
      for (final e in list) {
        children.add(_tile(e, g.name));
      }
    }
    final height = MediaQuery.sizeOf(context).height * 0.86;
    return Padding(
      padding: EdgeInsets.only(bottom: MediaQuery.viewInsetsOf(context).bottom),
      child: SizedBox(
        height: height,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Padding(
              padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
              child: Text(
                'Choose a version',
                style: Theme.of(context).textTheme.titleLarge,
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16),
              child: TextField(
                key: const Key('version-filter'),
                controller: _filter,
                decoration: const InputDecoration(
                  prefixIcon: Icon(Icons.search),
                  hintText: 'Filter versions',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                onChanged: (_) => setState(() {}),
              ),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: children.isEmpty
                  ? const Center(child: Text('No versions match'))
                  : SingleChildScrollView(
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.stretch,
                        children: children,
                      ),
                    ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _header(String text) => Padding(
    padding: const EdgeInsets.fromLTRB(16, 12, 16, 4),
    child: Text(
      text,
      style: const TextStyle(fontWeight: FontWeight.bold, fontSize: 13),
    ),
  );

  Widget _tile(VersionEntry e, String section) {
    final code = e.version.code;
    final selected = code == widget.selectedCode;
    return ListTile(
      key: Key('version-choice-$section-$code'),
      dense: true,
      selected: selected,
      title: Text(e.version.name),
      subtitle: Text(
        e.coversBook
            ? shortVersion(e.version)
            : '${shortVersion(e.version)} · Not in this book',
      ),
      trailing: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          if (selected)
            Icon(Icons.check, key: Key('version-tick-$section-$code')),
          IconButton(
            key: Key('version-fav-$section-$code'),
            tooltip: _favs.contains(code)
                ? 'Remove from favourites'
                : 'Add to favourites',
            icon: Icon(
              _favs.contains(code) ? Icons.star : Icons.star_border,
              color: _favs.contains(code) ? Colors.amber.shade800 : null,
            ),
            onPressed: () => _toggle(code),
          ),
        ],
      ),
      onTap: () => widget.onSelect(code),
    );
  }
}

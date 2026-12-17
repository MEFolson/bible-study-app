import '../data/bible_repository.dart';
import '../data/models.dart';

/// Catalogue groups shown in the version picker, in display order.
enum VersionGroup {
  english('English'),
  hebrewOt('Hebrew OT'),
  greekNt('Greek NT'),
  greekOt('Greek OT'),
  aramaic('Aramaic/Syriac'),
  latin('Latin'),
  other('Other');

  final String label;
  const VersionGroup(this.label);
}

/// Shown wherever a Vulgate-numbered text is on screen. Vulgate Psalms are not
/// the Hebrew or King James Psalms: Vulgate Psalm 22 is Hebrew Psalm 23.
const vulgateNumberingNote =
    'Vulgate numbering is not the King James numbering. In the Psalms, Vulgate Psalm 22 is Hebrew Psalm 23.';

const defaultFavouriteCodes = [
  'engbsb',
  'eng-kjv2006',
  'engylt',
  'englsv',
  'tahot',
  'tagnt',
  'sblgnt',
  'grcbrent',
];

const _shortNames = {
  'engbsb': 'BSB',
  'eng-kjv2006': 'KJV',
  'eng-kjv': 'KJV+Apoc',
  'engkjvcpb': 'KJV CPB',
  'eng-asv': 'ASV',
  'engasvbt': 'ASV Byz',
  'engylt': 'YLT',
  'englsv': 'LSV',
  'engojb': 'OJB',
  'engDBY': 'Darby',
  'engDRA': 'DRA',
  'enggnv': 'Geneva',
  'engjps': 'JPS 1917',
  'englee': 'Leeser',
  'engweb': 'WEB',
  'engwebp': 'WEB',
  'engwebu': 'WEB Updated',
  'tahot': 'Hebrew',
  'tagnt': 'TAGNT',
  'sblgnt': 'SBLGNT',
  'byz-rp2018': 'RP 2018',
  'nestle1904': 'Nestle 1904',
  'grcbrent': 'Brenton',
  'swete': 'Swete',
  'swete-og': 'Swete OG',
  'grctr': 'TR',
  'grc-tisch': 'Tischendorf',
  'grcbyz': 'Patriarchal',
  'latVUC': 'Vulgate',
  'heb': 'Delitzsch',
  'peshitta': 'Peshitta',
  'onkelos': 'Onkelos',
  'targum-jonathan': 'Tg Jonathan',
  'targum-writings': 'Tg Writings',
};

/// A short label for a chip or a stacked verse heading.
String shortVersion(Version v) =>
    _shortNames[v.code] ?? (v.name.length <= 18 ? v.name : v.code);

/// Group a version from its language, numbering scheme, and which testaments it contains.
VersionGroup groupFor(Version v, {bool ot = false, bool nt = false}) {
  switch (v.language) {
    case 'eng':
      return VersionGroup.english;
    case 'lat':
      return VersionGroup.latin;
    case 'syc':
    case 'syr':
    case 'arc':
      return VersionGroup.aramaic;
    case 'hbo':
      return VersionGroup.hebrewOt;
    case 'heb':
      if (nt && !ot) return VersionGroup.other;
      if (ot && !nt) return VersionGroup.hebrewOt;
      return VersionGroup.other;
    case 'grc':
      if (v.scheme == 'LXX') return VersionGroup.greekOt;
      if (ot && !nt) return VersionGroup.greekOt;
      if (nt && !ot) return VersionGroup.greekNt;
      if (ot && nt) return VersionGroup.greekOt;
      return VersionGroup.greekNt;
    default:
      return VersionGroup.other;
  }
}

VersionGroup groupForVersion(Version v, BibleRepository bible) {
  final ids = bible.booksOf(v);
  var ot = false;
  var nt = false;
  for (final id in ids) {
    final b = bible.bookById[id];
    if (b == null) continue;
    if (b.isOT) ot = true;
    if (b.isNT) nt = true;
  }
  return groupFor(v, ot: ot, nt: nt);
}

/// Null means the user has never chosen favourites, so the defaults apply.
/// An empty string means they cleared the list on purpose.
/// Put [chosen] in [slot]. If another slot already has it, the two slots swap.
List<String> placeCompare(List<String> codes, int slot, String chosen) {
  final next = [...codes];
  if (slot < 0 || slot >= next.length || next[slot] == chosen) return next;
  final other = next.indexOf(chosen);
  if (other >= 0) next[other] = next[slot];
  next[slot] = chosen;
  return next;
}

/// The favourite [delta] steps from [current], skipping codes already on screen.
String? nextFavourite(
  List<String> favourites,
  String current,
  int delta, {
  Set<String> skip = const {},
}) {
  if (favourites.length < 2 || delta == 0) return null;
  var i = favourites.indexOf(current);
  if (i < 0) i = 0;
  for (var n = 0; n < favourites.length; n++) {
    i = (i + delta) % favourites.length;
    if (i < 0) i += favourites.length;
    final code = favourites[i];
    if (code != current && !skip.contains(code)) return code;
  }
  return null;
}

List<String> parseFavourites(String? raw, Map<String, Version> byCode) {
  if (raw == null) {
    return defaultFavouriteCodes.where(byCode.containsKey).toList();
  }
  return [
    for (final part in raw.split(','))
      if (byCode.containsKey(part.trim())) part.trim(),
  ];
}

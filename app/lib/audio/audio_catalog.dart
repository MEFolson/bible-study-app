/// Book and chapter mapping for streamed human Bible audio.
///
/// BSB files live at openbible.com. HelloAO book IDs match Zagros USFM codes
/// (GEN, PSA, JHN, REV, TIT, …). Openbible file abbreviations match those IDs
/// except Titus, which is published as `Tts`.
///
/// WEB files are the public-domain World English Bible British Edition with
/// Deuterocanon recording on ebible.org. Book numbers follow that catalogue
/// (Genesis is 002, Psalms 020, John 073, Revelation 096).
library;

class BsbNarrator {
  final String id;
  final String name;
  final String fileSuffix;
  const BsbNarrator(this.id, this.name, this.fileSuffix);
}

const bsbNarrators = [
  BsbNarrator('souer', 'Bob Souer', ''),
  BsbNarrator('hays', 'Barry Hays', '_H'),
  BsbNarrator('gilbert', 'Jordan Gilbert', '_G'),
];

const defaultBsbNarratorId = 'souer';

const bsbVersionCodes = {'engbsb'};

const webVersionCodes = {
  'engwebp',
  'engwebu',
  'eng-web',
  'eng-web-c',
  'engwebpb',
  'eng-webbe',
};

class BsbBookAudio {
  final int number;
  final String abbr;
  const BsbBookAudio(this.number, this.abbr);
}

/// Openbible.com BSB file abbreviations, keyed by Zagros / USFM book code.
const bsbBookAudio = <String, BsbBookAudio>{
  'GEN': BsbBookAudio(1, 'Gen'),
  'EXO': BsbBookAudio(2, 'Exo'),
  'LEV': BsbBookAudio(3, 'Lev'),
  'NUM': BsbBookAudio(4, 'Num'),
  'DEU': BsbBookAudio(5, 'Deu'),
  'JOS': BsbBookAudio(6, 'Jos'),
  'JDG': BsbBookAudio(7, 'Jdg'),
  'RUT': BsbBookAudio(8, 'Rut'),
  '1SA': BsbBookAudio(9, '1Sa'),
  '2SA': BsbBookAudio(10, '2Sa'),
  '1KI': BsbBookAudio(11, '1Ki'),
  '2KI': BsbBookAudio(12, '2Ki'),
  '1CH': BsbBookAudio(13, '1Ch'),
  '2CH': BsbBookAudio(14, '2Ch'),
  'EZR': BsbBookAudio(15, 'Ezr'),
  'NEH': BsbBookAudio(16, 'Neh'),
  'EST': BsbBookAudio(17, 'Est'),
  'JOB': BsbBookAudio(18, 'Job'),
  'PSA': BsbBookAudio(19, 'Psa'),
  'PRO': BsbBookAudio(20, 'Pro'),
  'ECC': BsbBookAudio(21, 'Ecc'),
  'SNG': BsbBookAudio(22, 'Sng'),
  'ISA': BsbBookAudio(23, 'Isa'),
  'JER': BsbBookAudio(24, 'Jer'),
  'LAM': BsbBookAudio(25, 'Lam'),
  'EZK': BsbBookAudio(26, 'Ezk'),
  'DAN': BsbBookAudio(27, 'Dan'),
  'HOS': BsbBookAudio(28, 'Hos'),
  'JOL': BsbBookAudio(29, 'Jol'),
  'AMO': BsbBookAudio(30, 'Amo'),
  'OBA': BsbBookAudio(31, 'Oba'),
  'JON': BsbBookAudio(32, 'Jon'),
  'MIC': BsbBookAudio(33, 'Mic'),
  'NAM': BsbBookAudio(34, 'Nam'),
  'HAB': BsbBookAudio(35, 'Hab'),
  'ZEP': BsbBookAudio(36, 'Zep'),
  'HAG': BsbBookAudio(37, 'Hag'),
  'ZEC': BsbBookAudio(38, 'Zec'),
  'MAL': BsbBookAudio(39, 'Mal'),
  'MAT': BsbBookAudio(40, 'Mat'),
  'MRK': BsbBookAudio(41, 'Mrk'),
  'LUK': BsbBookAudio(42, 'Luk'),
  'JHN': BsbBookAudio(43, 'Jhn'),
  'ACT': BsbBookAudio(44, 'Act'),
  'ROM': BsbBookAudio(45, 'Rom'),
  '1CO': BsbBookAudio(46, '1Co'),
  '2CO': BsbBookAudio(47, '2Co'),
  'GAL': BsbBookAudio(48, 'Gal'),
  'EPH': BsbBookAudio(49, 'Eph'),
  'PHP': BsbBookAudio(50, 'Php'),
  'COL': BsbBookAudio(51, 'Col'),
  '1TH': BsbBookAudio(52, '1Th'),
  '2TH': BsbBookAudio(53, '2Th'),
  '1TI': BsbBookAudio(54, '1Ti'),
  '2TI': BsbBookAudio(55, '2Ti'),
  'TIT': BsbBookAudio(56, 'Tts'),
  'PHM': BsbBookAudio(57, 'Phm'),
  'HEB': BsbBookAudio(58, 'Heb'),
  'JAS': BsbBookAudio(59, 'Jas'),
  '1PE': BsbBookAudio(60, '1Pe'),
  '2PE': BsbBookAudio(61, '2Pe'),
  '1JN': BsbBookAudio(62, '1Jn'),
  '2JN': BsbBookAudio(63, '2Jn'),
  '3JN': BsbBookAudio(64, '3Jn'),
  'JUD': BsbBookAudio(65, 'Jud'),
  'REV': BsbBookAudio(66, 'Rev'),
};

/// eBible WEBBE file numbers, keyed by Zagros book code.
const webBookNumbers = <String, int>{
  'GEN': 2,
  'EXO': 3,
  'LEV': 4,
  'NUM': 5,
  'DEU': 6,
  'JOS': 7,
  'JDG': 8,
  'RUT': 9,
  '1SA': 10,
  '2SA': 11,
  '1KI': 12,
  '2KI': 13,
  '1CH': 14,
  '2CH': 15,
  'EZR': 16,
  'NEH': 17,
  'EST': 18,
  'JOB': 19,
  'PSA': 20,
  'PRO': 21,
  'ECC': 22,
  'SNG': 23,
  'ISA': 24,
  'JER': 25,
  'LAM': 26,
  'EZK': 27,
  'DAN': 28,
  'HOS': 29,
  'JOL': 30,
  'AMO': 31,
  'OBA': 32,
  'JON': 33,
  'MIC': 34,
  'NAM': 35,
  'HAB': 36,
  'ZEP': 37,
  'HAG': 38,
  'ZEC': 39,
  'MAL': 40,
  'TOB': 41,
  'JDT': 42,
  'ESG': 43,
  'WIS': 45,
  'SIR': 46,
  'BAR': 47,
  '1MA': 52,
  '2MA': 53,
  '1ES': 54,
  'MAN': 55,
  '3MA': 57,
  '2ES': 58,
  '4MA': 59,
  'DAG': 66,
  'MAT': 70,
  'MRK': 71,
  'LUK': 72,
  'JHN': 73,
  'ACT': 74,
  'ROM': 75,
  '1CO': 76,
  '2CO': 77,
  'GAL': 78,
  'EPH': 79,
  'PHP': 80,
  'COL': 81,
  '1TH': 82,
  '2TH': 83,
  '1TI': 84,
  '2TI': 85,
  'TIT': 86,
  'PHM': 87,
  'HEB': 88,
  'JAS': 89,
  '1PE': 90,
  '2PE': 91,
  '1JN': 92,
  '2JN': 93,
  '3JN': 94,
  'JUD': 95,
  'REV': 96,
};

bool isBsbVersion(String code) => bsbVersionCodes.contains(code);

bool isWebVersion(String code) => webVersionCodes.contains(code);

bool hasHumanAudio(String versionCode) =>
    isBsbVersion(versionCode) || isWebVersion(versionCode);

BsbNarrator narratorById(String id) => bsbNarrators.firstWhere(
  (n) => n.id == id,
  orElse: () => bsbNarrators.first,
);

/// HelloAO / USFM book id for a Zagros book code. The two catalogues match.
String? helloaoBookId(String bookCode) =>
    bsbBookAudio.containsKey(bookCode) ? bookCode : null;

String? bsbChapterAudioUrl(String bookCode, int chapter, String narratorId) {
  final book = bsbBookAudio[bookCode];
  if (book == null || chapter < 1) return null;
  final narrator = narratorById(narratorId);
  final nn = book.number.toString().padLeft(2, '0');
  final cc = chapter.toString().padLeft(3, '0');
  return 'https://openbible.com/audio/${narrator.id}/BSB_${nn}_${book.abbr}_$cc${narrator.fileSuffix}.mp3';
}

String? webChapterAudioUrl(String bookCode, int chapter) {
  final number = webBookNumbers[bookCode];
  if (number == null || chapter < 1) return null;
  final nnn = number.toString().padLeft(3, '0');
  // Psalms run to 150, so those chapter numbers are three digits.
  final cc = bookCode == 'PSA'
      ? chapter.toString().padLeft(3, '0')
      : chapter.toString().padLeft(2, '0');
  return 'https://ebible.org/eng-webbe/mp3/eng-webbe_${nnn}_${bookCode}_$cc.mp3';
}

String? humanChapterAudioUrl({
  required String versionCode,
  required String bookCode,
  required int chapter,
  String narratorId = defaultBsbNarratorId,
}) {
  if (isBsbVersion(versionCode)) {
    return bsbChapterAudioUrl(bookCode, chapter, narratorId);
  }
  if (isWebVersion(versionCode)) {
    return webChapterAudioUrl(bookCode, chapter);
  }
  return null;
}

String bsbTimingsUrl(String bookCode, int chapter, String narratorId) =>
    'https://bible.helloao.org/api/BSB/$bookCode/$chapter.$narratorId.audioTimings.json';

/// Live BSB timings are currently served on the AAB edition of the same MP3s.
String bsbFallbackTimingsUrl(String bookCode, int chapter, String narratorId) =>
    'https://bible.helloao.org/api/AAB/$bookCode/$chapter.$narratorId.audioTimings.json';

String cacheFileName({
  required String versionCode,
  required String bookCode,
  required int chapter,
  String narratorId = defaultBsbNarratorId,
}) {
  if (isBsbVersion(versionCode)) {
    return 'bsb_${narratorId}_${bookCode}_$chapter.mp3';
  }
  return 'web_${bookCode}_$chapter.mp3';
}

String timingsCacheFileName({
  required String bookCode,
  required int chapter,
  required String narratorId,
}) => 'bsb_${narratorId}_${bookCode}_$chapter.timings.json';

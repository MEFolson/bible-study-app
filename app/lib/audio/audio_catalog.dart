/// Book and chapter mapping for streamed human Bible audio.
///
/// BSB files live at openbible.com. HelloAO book IDs match Zagros USFM codes
/// (GEN, PSA, JHN, REV, TIT, …). Openbible file abbreviations match those IDs
/// except Titus, which is published as `Tts`.
///
/// World English Bible Classic (`eng-web`) uses Winfred W. Henson's public
/// domain Yahweh recording (WEBW) on PublicDomainAudioBibles.com. Folder names
/// and chapter-number width follow that catalogue exactly, including Nahum
/// (`NAM` in Zagros, `NAH` in the MP3 names), 3-digit Psalms/Amos/Obadiah, and
/// unpadded 1–2 Corinthians chapters 1–9.
///
/// The other WEB editions write "the LORD" and keep the public-domain British
/// Edition recording on ebible.org. Book numbers follow that catalogue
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

/// World English Bible Classic: the text writes Yahweh, so human audio is WEBW.
const webClassicVersionCodes = {'eng-web'};

/// WEB editions whose text writes "the LORD". These keep the British Edition
/// recording, including the deuterocanonical books on that catalogue.
const webBritishVersionCodes = {
  'engwebp',
  'engwebu',
  'eng-web-c',
  'engwebpb',
  'eng-webbe',
};

const webVersionCodes = {...webClassicVersionCodes, ...webBritishVersionCodes};

const webwBaseUrl = 'https://publicdomainaudiobibles.com';
const webwNarratorName = 'Winfred W. Henson';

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

class WebwBookAudio {
  final String folder;
  final String filePrefix;

  /// 2 or 3 for zero-padded chapter numbers. 0 means no padding (`1CO1.mp3`).
  final int chapterDigits;
  const WebwBookAudio(this.folder, this.filePrefix, [this.chapterDigits = 2]);
}

/// PublicDomainAudioBibles.com WEBW folders and file prefixes, keyed by Zagros
/// book code. Chapter counts are the Protestant 66-book canon.
const webwBookAudio = <String, WebwBookAudio>{
  'GEN': WebwBookAudio('01_Gen', 'GEN', 2),
  'EXO': WebwBookAudio('02_Exo', 'EXO', 2),
  'LEV': WebwBookAudio('03_Lev', 'LEV', 2),
  'NUM': WebwBookAudio('04_Num', 'NUM', 2),
  'DEU': WebwBookAudio('05_Deu', 'DEU', 2),
  'JOS': WebwBookAudio('06_Jos', 'JOS', 2),
  'JDG': WebwBookAudio('07_Jdg', 'JDG', 2),
  'RUT': WebwBookAudio('08_Rut', 'RUT', 2),
  '1SA': WebwBookAudio('09_1Sam', '1SA', 2),
  '2SA': WebwBookAudio('10_2Sam', '2SA', 2),
  '1KI': WebwBookAudio('11_1Kings', '1KI', 2),
  '2KI': WebwBookAudio('12_2Kings', '2KI', 2),
  '1CH': WebwBookAudio('13_1Chron', '1CH', 2),
  '2CH': WebwBookAudio('14_2Chron', '2CH', 2),
  'EZR': WebwBookAudio('15_Ezra', 'EZR', 2),
  'NEH': WebwBookAudio('16_Neh', 'NEH', 2),
  'EST': WebwBookAudio('17_Est', 'EST', 2),
  'JOB': WebwBookAudio('18_Job', 'JOB', 2),
  'PSA': WebwBookAudio('19_Psa', 'PSA', 3),
  'PRO': WebwBookAudio('20_Prov', 'PRO', 2),
  'ECC': WebwBookAudio('21_Ecc', 'ECC', 2),
  'SNG': WebwBookAudio('22_Song', 'SNG', 2),
  'ISA': WebwBookAudio('23_Isa', 'ISA', 2),
  'JER': WebwBookAudio('24_Jer', 'JER', 2),
  'LAM': WebwBookAudio('25_Lam', 'LAM', 2),
  'EZK': WebwBookAudio('26_Ezk', 'EZK', 2),
  'DAN': WebwBookAudio('27_Dan', 'DAN', 2),
  'HOS': WebwBookAudio('28_Hos', 'HOS', 2),
  'JOL': WebwBookAudio('29_Joel', 'JOL', 2),
  'AMO': WebwBookAudio('30_Amos', 'AMO', 3),
  'OBA': WebwBookAudio('31_Oba', 'OBA', 3),
  'JON': WebwBookAudio('32_Jon', 'JON', 2),
  'MIC': WebwBookAudio('33_Mic', 'MIC', 2),
  'NAM': WebwBookAudio('34_Nah', 'NAH', 2),
  'HAB': WebwBookAudio('35_Hab', 'HAB', 2),
  'ZEP': WebwBookAudio('36_Zep', 'ZEP', 2),
  'HAG': WebwBookAudio('37_Hag', 'HAG', 2),
  'ZEC': WebwBookAudio('38_Zec', 'ZEC', 2),
  'MAL': WebwBookAudio('39_Mal', 'MAL', 2),
  'MAT': WebwBookAudio('40_Mat', 'MAT', 2),
  'MRK': WebwBookAudio('41_Mark', 'MRK', 2),
  'LUK': WebwBookAudio('42_Luke', 'LUK', 2),
  'JHN': WebwBookAudio('43_John', 'JHN', 2),
  'ACT': WebwBookAudio('44_Acts', 'ACT', 2),
  'ROM': WebwBookAudio('45_Rom', 'ROM', 2),
  '1CO': WebwBookAudio('46_1Cor', '1CO', 0),
  '2CO': WebwBookAudio('47_2Cor', '2CO', 0),
  'GAL': WebwBookAudio('48_Gal', 'GAL', 2),
  'EPH': WebwBookAudio('49_Eph', 'EPH', 2),
  'PHP': WebwBookAudio('50_Phi', 'PHP', 2),
  'COL': WebwBookAudio('51_Col', 'COL', 2),
  '1TH': WebwBookAudio('52_1Th', '1TH', 2),
  '2TH': WebwBookAudio('53_2Th', '2TH', 2),
  '1TI': WebwBookAudio('54_1Ti', '1TI', 2),
  '2TI': WebwBookAudio('55_2Ti', '2TI', 2),
  'TIT': WebwBookAudio('56_Tit', 'TIT', 2),
  'PHM': WebwBookAudio('57_Phile', 'PHM', 2),
  'HEB': WebwBookAudio('58_Heb', 'HEB', 2),
  'JAS': WebwBookAudio('59_James', 'JAS', 2),
  '1PE': WebwBookAudio('60_1Pe', '1PE', 2),
  '2PE': WebwBookAudio('61_2Pe', '2PE', 2),
  '1JN': WebwBookAudio('62_1Jn', '1JN', 2),
  '2JN': WebwBookAudio('63_2Jn', '2JN', 2),
  '3JN': WebwBookAudio('64_3Jn', '3JN', 2),
  'JUD': WebwBookAudio('65_Jud', 'JUD', 2),
  'REV': WebwBookAudio('66_Rev', 'REV', 2),
};

/// Protestant chapter counts for the 66 books in [webwBookAudio].
const webwChapterCounts = <String, int>{
  'GEN': 50,
  'EXO': 40,
  'LEV': 27,
  'NUM': 36,
  'DEU': 34,
  'JOS': 24,
  'JDG': 21,
  'RUT': 4,
  '1SA': 31,
  '2SA': 24,
  '1KI': 22,
  '2KI': 25,
  '1CH': 29,
  '2CH': 36,
  'EZR': 10,
  'NEH': 13,
  'EST': 10,
  'JOB': 42,
  'PSA': 150,
  'PRO': 31,
  'ECC': 12,
  'SNG': 8,
  'ISA': 66,
  'JER': 52,
  'LAM': 5,
  'EZK': 48,
  'DAN': 12,
  'HOS': 14,
  'JOL': 3,
  'AMO': 9,
  'OBA': 1,
  'JON': 4,
  'MIC': 7,
  'NAM': 3,
  'HAB': 3,
  'ZEP': 3,
  'HAG': 2,
  'ZEC': 14,
  'MAL': 4,
  'MAT': 28,
  'MRK': 16,
  'LUK': 24,
  'JHN': 21,
  'ACT': 28,
  'ROM': 16,
  '1CO': 16,
  '2CO': 13,
  'GAL': 6,
  'EPH': 6,
  'PHP': 4,
  'COL': 4,
  '1TH': 5,
  '2TH': 3,
  '1TI': 6,
  '2TI': 4,
  'TIT': 3,
  'PHM': 1,
  'HEB': 13,
  'JAS': 5,
  '1PE': 5,
  '2PE': 3,
  '1JN': 5,
  '2JN': 1,
  '3JN': 1,
  'JUD': 1,
  'REV': 22,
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

bool isWebClassicVersion(String code) => webClassicVersionCodes.contains(code);

bool isWebBritishVersion(String code) => webBritishVersionCodes.contains(code);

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

String webwChapterFileName(WebwBookAudio book, int chapter) {
  final digits = book.chapterDigits;
  final cc = digits <= 0 ? '$chapter' : chapter.toString().padLeft(digits, '0');
  return '${book.filePrefix}$cc.mp3';
}

String? webwChapterAudioUrl(String bookCode, int chapter) {
  final book = webwBookAudio[bookCode];
  final max = webwChapterCounts[bookCode];
  if (book == null || max == null || chapter < 1 || chapter > max) return null;
  final file = webwChapterFileName(book, chapter);
  return '$webwBaseUrl/content/mp3/WEBW/${book.folder}/$file';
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
  if (isWebClassicVersion(versionCode)) {
    return webwChapterAudioUrl(bookCode, chapter);
  }
  if (isWebBritishVersion(versionCode)) {
    return webChapterAudioUrl(bookCode, chapter);
  }
  return null;
}

String humanNarrationLabel(
  String versionCode, {
  String narratorId = defaultBsbNarratorId,
}) {
  if (isBsbVersion(versionCode)) return narratorById(narratorId).name;
  if (isWebClassicVersion(versionCode)) return webwNarratorName;
  if (isWebBritishVersion(versionCode)) return 'WEB British Edition';
  return 'Human narration';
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
  if (isWebClassicVersion(versionCode)) {
    return 'webw_${bookCode}_$chapter.mp3';
  }
  return 'web_${bookCode}_$chapter.mp3';
}

String timingsCacheFileName({
  required String bookCode,
  required int chapter,
  required String narratorId,
}) => 'bsb_${narratorId}_${bookCode}_$chapter.timings.json';

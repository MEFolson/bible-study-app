import 'package:bible_study/audio/audio_catalog.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('BSB HelloAO book IDs match Zagros USFM codes', () {
    expect(helloaoBookId('GEN'), 'GEN');
    expect(helloaoBookId('PSA'), 'PSA');
    expect(helloaoBookId('JHN'), 'JHN');
    expect(helloaoBookId('REV'), 'REV');
    expect(helloaoBookId('TIT'), 'TIT');
    expect(helloaoBookId('TOB'), isNull);
  });

  test('BSB chapter URLs use the verified openbible mapping', () {
    expect(
      bsbChapterAudioUrl('GEN', 1, 'souer'),
      'https://openbible.com/audio/souer/BSB_01_Gen_001.mp3',
    );
    expect(
      bsbChapterAudioUrl('PSA', 23, 'hays'),
      'https://openbible.com/audio/hays/BSB_19_Psa_023_H.mp3',
    );
    expect(
      bsbChapterAudioUrl('JHN', 3, 'gilbert'),
      'https://openbible.com/audio/gilbert/BSB_43_Jhn_003_G.mp3',
    );
    expect(
      bsbChapterAudioUrl('REV', 22, 'souer'),
      'https://openbible.com/audio/souer/BSB_66_Rev_022.mp3',
    );
    expect(
      bsbChapterAudioUrl('TIT', 1, 'souer'),
      'https://openbible.com/audio/souer/BSB_56_Tts_001.mp3',
    );
    expect(bsbChapterAudioUrl('GEN', 1, 'souer'), contains('souer'));
    expect(narratorById('missing').id, defaultBsbNarratorId);
  });

  test('WEB chapter URLs use the verified eBible WEBBE mapping', () {
    expect(
      webChapterAudioUrl('GEN', 1),
      'https://ebible.org/eng-webbe/mp3/eng-webbe_002_GEN_01.mp3',
    );
    expect(
      webChapterAudioUrl('PSA', 23),
      'https://ebible.org/eng-webbe/mp3/eng-webbe_020_PSA_023.mp3',
    );
    expect(
      webChapterAudioUrl('JHN', 3),
      'https://ebible.org/eng-webbe/mp3/eng-webbe_073_JHN_03.mp3',
    );
    expect(
      webChapterAudioUrl('REV', 22),
      'https://ebible.org/eng-webbe/mp3/eng-webbe_096_REV_22.mp3',
    );
    expect(webChapterAudioUrl('LJE', 1), isNull);
  });

  test('human audio is offered for BSB and WEB editions only', () {
    expect(hasHumanAudio('engbsb'), isTrue);
    expect(hasHumanAudio('engwebp'), isTrue);
    expect(hasHumanAudio('engwebu'), isTrue);
    expect(hasHumanAudio('eng-webbe'), isTrue);
    expect(hasHumanAudio('eng-kjv2006'), isFalse);
    expect(
      humanChapterAudioUrl(
        versionCode: 'eng-kjv2006',
        bookCode: 'GEN',
        chapter: 1,
      ),
      isNull,
    );
  });
}

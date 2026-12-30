import 'package:flutter_test/flutter_test.dart';
import 'package:saguki/lang.dart';

void main() {
  test('detectLang', () {
    expect(detectLang('べんきょう'), 'ja');
    expect(detectLang('勉強する'), 'ja'); // kana wins
    expect(detectLang('學生', fallback: 'ja'), 'zh-Hant'); // traditional form
    expect(detectLang('学生', fallback: 'zh-Hant'), 'ja'); // shinjitai form
    expect(detectLang('我們'), 'zh-Hant');
    expect(detectLang('電話', fallback: 'zh-Hant'), 'zh-Hant'); // ambiguous → deck
    expect(detectLang('電話', fallback: 'ja'), 'ja');
    expect(detectLang('학생'), 'ko');
    expect(detectLang('привет'), 'ru');
    expect(detectLang('Ёлка', fallback: 'ru'), 'ru');
    expect(detectLang('study'), 'en');
    expect(detectLang('学生', fallback: 'zh-Hans'), 'zh-Hans');
  });

  test('every deck language has its own voice', () {
    expect(ttsLocale('ru'), 'ru-RU');
    expect(languages.keys.map(ttsLocale).toSet().length, languages.length);
  });

  test('pickVoice: Russian is a woman, the rest keep the first exact match', () {
    Map v(String name, String locale, [String? gender]) => {'name': name, 'locale': locale, 'gender': gender};
    final android = [
      v('ja-jp-x-jab-local', 'ja-JP'),
      v('ru-ru-x-rud-local', 'ru-RU'),
      v('ru-ru-x-dfc-network', 'ru-RU'),
      v('ru-ru-x-rue-local', 'ru-RU'),
    ];
    expect(pickVoice(android, 'ru')!['name'], 'ru-ru-x-rue-local');
    expect(pickVoice(android.sublist(0, 3), 'ru')!['name'], 'ru-ru-x-dfc-network');
    expect(pickVoice(android.sublist(0, 2), 'ru')!['name'], 'ru-ru-x-rud-local'); // only a man installed
    expect(pickVoice(android, 'ja')!['name'], 'ja-jp-x-jab-local');
    expect(pickVoice(android, 'ko'), null);
    final windows = [v('Microsoft Pavel', 'ru-RU', 'male'), v('Microsoft Irina', 'ru-RU', 'female')];
    expect(pickVoice(windows, 'ru')!['name'], 'Microsoft Irina');
  });
}

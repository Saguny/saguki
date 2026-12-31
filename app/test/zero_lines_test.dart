import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:saguki/profile.dart' show prefs;
import 'package:saguki/zero_lines.dart';

Map<String, dynamic> lines(String file, String name) {
  final s = File('assets/zero/$file').readAsStringSync(), head = '\nconst $name =';
  return jsonDecode(s.substring(s.indexOf(head) + head.length, s.lastIndexOf(';')));
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('the Russian lines match the Chinese ones, line for line', () {
    final zh = lines('lines.js', 'LINES'), ru = lines('lines_ru.js', 'LINES_RU');
    List<String> holes(String s) => [for (final m in RegExp(r'\{[^}]*\}').allMatches(s)) m[0]!]..sort();
    expect(ru.keys.toSet(), zh.keys.toSet());
    for (final pool in zh.keys) {
      expect((ru[pool] as List).length, (zh[pool] as List).length, reason: pool);
      for (final (i, l) in (zh[pool] as List).indexed) {
        expect(holes(ru[pool][i]), holes(l[0]), reason: '$pool $i');
      }
    }
  });

  test('Russian counts', () {
    String cards(int n) => zeroCounted(n, '张', ru: true);
    expect([1, 2, 5, 11, 12, 21, 22, 111, 114].map(cards).toList(), [
      '1 карточка', '2 карточки', '5 карточек', '11 карточек', '12 карточек', //
      '21 карточка', '22 карточки', '111 карточек', '114 карточек',
    ]);
    expect(zeroCounted(3, '天', ru: true), '3 дня');
    expect(zeroCounted(42, '张'), '42张');
  });

  test('zeroLine speaks the language picked on her tab', () async {
    expect((await zeroLine('notify_bratty', {'due': 3}))!.$1, contains(RegExp(r'\p{Script=Han}', unicode: true)));
    prefs.value = {'zeroLang': 'ru'};
    final said = {for (var i = 0; i < 40; i++) (await zeroLine('notify_bratty', {'due': 3}))!};
    expect(said, contains(('Эй, ещё 3 карточки. Я тебя вовсе не жду.', "hey, 3 cards aren't done. not that I'm waiting.")));
    prefs.value = {};
  });
}

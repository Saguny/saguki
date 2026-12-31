/// Zero's lines (assets/zero/lines.js, lines_ru.js) for the places she shows up outside her tab: reminders,
/// the end of a review session.
library;

import 'dart:convert';
import 'dart:math';

import 'package:flutter/services.dart';

import 'db.dart';
import 'profile.dart' show pref;

final _files = <String, Future<Map<String, dynamic>>>{};

/// A lines file: plain JSON after `const [name] =`.
Future<Map<String, dynamic>> _load(String file, String name) =>
    _files[file] ??= rootBundle.loadString('assets/zero/$file').then((s) {
      final head = '\nconst $name =';
      return jsonDecode(s.substring(s.indexOf(head) + head.length, s.lastIndexOf(';'))) as Map<String, dynamic>;
    });

/// `5张`, or `5 карточек` in Russian: same as counted() in index.html.
String zeroCounted(int n, String unit, {bool ru = false}) {
  if (!ru) return '$n$unit';
  final forms = const {
    '张': ['карточка', 'карточки', 'карточек'],
    '天': ['день', 'дня', 'дней'],
    '点': ['час', 'часа', 'часов'],
  }[unit]!;
  final a = n % 10, b = n % 100;
  return '$n ${forms[a == 1 && b != 11 ? 0 : a >= 2 && a <= 4 && (b < 12 || b > 14) ? 1 : 2]}';
}

/// A random line from [pool] as (Chinese or Russian, English), with {due张}-style holes filled from [n].
Future<(String, String)?> zeroLine(String pool, [Map<String, int> n = const {}]) async {
  final ru = pref('zeroLang') == 'ru';
  final ls = (await _load('lines.js', 'LINES'))[pool] as List?;
  if (ls == null || ls.isEmpty) return null;
  final i = Random().nextInt(ls.length), l = ls[i] as List;
  final said = ru ? ((await _load('lines_ru.js', 'LINES_RU'))[pool] as List)[i] : l[0];
  String fill(String s) => s.replaceAllMapped(RegExp(r'\{(\w+)([张天点]?)\}'),
      (m) => m[2]!.isEmpty ? '${n[m[1]] ?? ''}' : zeroCounted(n[m[1]] ?? 0, m[2]!, ru: ru));
  return (fill(said as String), fill(l[1] as String));
}

/// Her temperament on [day]: the same hash as temper() in index.html, so a reminder matches her mood that day.
String zeroTemper(DateTime day) {
  var h = 7;
  for (final c in dayStart(day).toIso8601String().substring(0, 10).codeUnits) {
    h = (h * 31 + c) & 0xFFFFFFFF;
  }
  return const ['sweet', 'clingy', 'bratty', 'spacey'][h % 4];
}

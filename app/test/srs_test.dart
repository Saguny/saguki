import 'package:drift/drift.dart' show Value;
import 'package:drift/native.dart';
import 'package:flutter/services.dart';
import 'package:flutter/material.dart' hide Card;
import 'package:flutter_test/flutter_test.dart';
import 'package:saguki/db.dart';
import 'package:saguki/review.dart';
import 'package:saguki/srs.dart';

void main() {
  test('keep practicing: extra new cards past the limit, then review ahead', () async {
    db = AppDb(NativeDatabase.memory());
    await db.into(db.decks).insert(DecksCompanion.insert(id: const Value('d'), name: 'JP', newPerDay: const Value(0)));
    final deck = await db.select(db.decks).getSingle();
    await db.saveNote(const NotesCompanion(deckId: Value('d'), term: Value('新')));
    await db.saveNote(const NotesCompanion(deckId: Value('d'), term: Value('旧')));
    final [a, b] = await db.select(db.cards).get();
    final later = DateTime.now().add(const Duration(days: 3));
    await db.update(db.cards).replace(b.copyWith(reps: 3, state: 2, due: later));

    expect(await db.nextCard(deck), null); // limit used up, nothing due
    expect((await db.nextCard(deck, extraNew: 10))!.card.id, a.id);
    expect(await db.remaining(deck, extraNew: 10), 1);
    await db.update(db.cards).replace(a.copyWith(reps: 1, state: 2, due: later.add(const Duration(days: 1))));
    expect(await db.nextCard(deck, extraNew: 10), null);
    expect((await db.nextCard(deck, extraNew: 10, ahead: true))!.card.id, b.id); // soonest first
  });

  test('swipe right grades by recall time against your usual', () async {
    db = AppDb(NativeDatabase.memory());
    await db.into(db.decks).insert(DecksCompanion.insert(id: const Value('d'), name: 'JP'));
    await db.saveNote(const NotesCompanion(deckId: Value('d'), term: Value('勉強')));
    final fresh = (await db.select(db.cards).get()).single;
    final review = fresh.copyWith(reps: 5, state: 2);

    expect(await thinkBaseline('ja'), null); // no history yet
    // Defaults (5 s usual): quick → Easy, slow → Hard, in between → Good.
    expect(autoGrade(review, 2000, null), 4);
    expect(autoGrade(review, 5000, null), 3);
    expect(autoGrade(review, 10000, null), 2);
    expect(autoGrade(review, 90000, null), 3); // walked away: no signal
    expect(autoGrade(fresh, 1000, null), 3); // never Easy on a new card

    // 25 recalled reviews at 2 s make 2 s the baseline, so 2.5 s is now ordinary.
    final now = DateTime.now();
    for (var i = 0; i < 25; i++) {
      await db.into(db.reviewLogs).insert(ReviewLogsCompanion.insert(
          cardId: fresh.id, rating: 3, reviewedAt: now, durationMs: 4000, wasNew: false, thinkMs: const Value(2000)));
    }
    final base = await thinkBaseline('ja');
    expect(base, 2000);
    expect(autoGrade(review, 2500, base), 3);
    expect(autoGrade(review, 1000, base), 4);
    expect(autoGrade(review, 4000, base), 2);
    expect(await thinkBaseline('zh-Hant'), null); // per language
  });

  testWidgets('swiping the revealed card left records Again, right the auto grade', (tester) async {
    db = AppDb(NativeDatabase.memory());
    await tester.runAsync(() async {
      await db.into(db.decks).insert(DecksCompanion.insert(id: const Value('d'), name: 'JP'));
      await db.saveNote(const NotesCompanion(deckId: Value('d'), term: Value('一')));
      await db.saveNote(const NotesCompanion(deckId: Value('d'), term: Value('二')));
    });
    final deck = await tester.runAsync(() => db.select(db.decks).getSingle());
    await tester.pumpWidget(MaterialApp(home: ReviewPage(deck!)));

    Future<int?> swipe(double dx) async {
      for (var i = 0; i < 20 && find.byType(RubyText).evaluate().isEmpty; i++) {
        await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 20)));
        await tester.pump();
      }
      await tester.tap(find.byType(RubyText));
      await tester.pump();
      await tester.drag(find.byType(RubyText), Offset(dx, 0));
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
      final logs = await tester.runAsync(() => db.select(db.reviewLogs).get());
      return logs!.isEmpty ? null : logs.last.rating;
    }

    expect(await swipe(-400), 1);
    expect(await swipe(400), 3); // new card, ordinary speed → Good
    await tester.runAsync(() => db.close());
  });

  testWidgets('a revealed card has a button (and R) to hear the word again', (tester) async {
    final spoken = <String>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('flutter_tts'), (c) async {
      if (c.method == 'speak') spoken.add('${c.arguments is Map ? c.arguments['text'] : c.arguments}');
      return c.method == 'getVoices' ? <Object?>[] : 1;
    });
    db = AppDb(NativeDatabase.memory());
    await tester.runAsync(() async {
      await db.into(db.decks).insert(DecksCompanion.insert(id: const Value('d'), name: 'RU', language: const Value('ru')));
      await db.saveNote(const NotesCompanion(deckId: Value('d'), term: Value('привет')));
    });
    final deck = await tester.runAsync(() => db.select(db.decks).getSingle());
    await tester.pumpWidget(MaterialApp(home: ReviewPage(deck!)));
    Future<void> settle() async {
      await tester.runAsync(() => Future.delayed(const Duration(milliseconds: 40)));
      await tester.pump(const Duration(milliseconds: 400));
    }

    for (var i = 0; i < 20 && find.byType(RubyText).evaluate().isEmpty; i++) {
      await settle();
    }
    final button = find.byIcon(Icons.volume_up_outlined);
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await settle();
    expect(button, findsNothing); // not before the reveal: it would give the reading away
    expect(spoken, isEmpty);
    await tester.tap(find.byType(RubyText));
    await settle();
    expect(spoken, ['привет']); // read on reveal
    await settle(); // the card has turned over
    await tester.tap(button);
    await settle();
    await tester.sendKeyEvent(LogicalKeyboardKey.keyR);
    await settle();
    expect(spoken, ['привет', 'привет', 'привет']);
    expect((await tester.runAsync(() => db.select(db.reviewLogs).get())), isEmpty); // listening isn't an answer
    await tester.runAsync(() => db.close());
  });
}

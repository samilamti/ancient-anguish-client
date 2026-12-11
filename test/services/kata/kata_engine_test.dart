import 'package:ancient_anguish_client/services/kata/kata_engine.dart';
import 'package:ancient_anguish_client/services/parser/battle_text_classifier.dart';
import 'package:flutter_test/flutter_test.dart';

/// Commands of the next [n] steps (`-` for an idle second, `x` past the end).
List<String> run(KataEngine e, int n) => [
      for (var i = 0; i < n; i++)
        switch (e.next()) {
          null => 'x',
          KataStep(command: null) => '-',
          KataStep(:final command?) => command,
        }
    ];

void main() {
  test('Battle fires one slot per call and loops after the last action', () {
    final e = KataEngine(
        battle: ['kick', 'punch', 'cast heal', '', '', '', '', '', '', '']);
    expect(e.battleLength, 3);
    expect(run(e, 7),
        ['kick', 'punch', 'cast heal', 'kick', 'punch', 'cast heal', 'kick']);
  });

  test('empty slots inside a section are idle seconds', () {
    final e = KataEngine(battle: ['kick', '', 'punch', '', '']);
    expect(run(e, 4), ['kick', '-', 'punch', 'kick']);
  });

  test('Start runs once, then Battle loops, then End runs once', () {
    final e = KataEngine(
      start: ['wield axe', '', 'shout', '', ''],
      battle: ['kick', 'punch'],
      end: ['get all from corpse', 'bury corpse', '', ''],
    );
    expect(run(e, 6), ['wield axe', '-', 'shout', 'kick', 'punch', 'kick']);
    e.end();
    expect(run(e, 3), ['get all from corpse', 'bury corpse', 'x']);
    expect(e.finished, isTrue);
  });

  test('ending during Start skips the rest of Start and all of Battle', () {
    final e = KataEngine(start: ['a', 'b', 'c'], battle: ['kick'], end: ['z']);
    expect(run(e, 1), ['a']);
    e.end();
    e.end(); // a second end signal changes nothing
    expect(run(e, 2), ['z', 'x']);
  });

  test('steps carry their section and 1-based slot', () {
    final e = KataEngine(start: ['a'], battle: ['', 'b'], end: ['z']);
    final s = [e.next()!, e.next()!, e.next()!];
    expect(s.map((x) => (x.section, x.slot)), [
      (KataSection.start, 1),
      (KataSection.battle, 1),
      (KataSection.battle, 2),
    ]);
    e.end();
    expect((e.next()!.section, e.next()), (KataSection.end, null));
  });

  test('an empty Battle idles after Start until the fight ends', () {
    final e = KataEngine(start: ['a'], end: ['z']);
    expect(run(e, 3), ['a', 'x', 'x']);
    expect(e.ended, isFalse);
    e.end();
    expect(run(e, 1), ['z']);
  });

  test('all empty is empty and never fires', () {
    final e = KataEngine(
        start: List.filled(5, ' '), battle: List.filled(10, '  '));
    expect(e.isEmpty, isTrue);
    expect(e.next(), isNull);
  });

  test('only your own blows start a fight', () {
    expect(KataEngine.startsFight(BattleLineKind.yourHit), isTrue);
    expect(KataEngine.startsFight(BattleLineKind.incomingMiss), isTrue);
    expect(KataEngine.startsFight(BattleLineKind.otherHit), isFalse);
    expect(KataEngine.startsFight(BattleLineKind.vitals), isFalse);
    expect(KataEngine.startsFight(BattleLineKind.resolution), isFalse);
  });
}

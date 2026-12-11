import 'package:ancient_anguish_client/models/battle_stats.dart';
import 'package:ancient_anguish_client/providers/battle_stats_provider.dart';
import 'package:ancient_anguish_client/providers/connection_provider.dart';
import 'package:ancient_anguish_client/providers/kata_provider.dart';
import 'package:ancient_anguish_client/providers/local_features_provider.dart';
import 'package:ancient_anguish_client/providers/settings_provider.dart';
import 'package:ancient_anguish_client/services/connection/connection_service.dart';
import 'package:ancient_anguish_client/services/kata/kata_engine.dart';
import 'package:ancient_anguish_client/services/parser/battle_text_classifier.dart';
import 'package:fake_async/fake_async.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';

class _Service extends TcpConnectionService {
  final List<String> sent = [];

  @override
  bool get isConnected => true;

  @override
  void sendCommand(String command) => sent.add(command);
}

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late _Service service;
  late ProviderContainer c;

  void setUpContainer(FakeAsync async, List<String> slots,
      {List<String> start = const [], List<String> end = const []}) {
    service = _Service();
    c = ProviderContainer(overrides: [
      connectionServiceProvider.overrideWithValue(service),
      localFeaturesAvailableProvider.overrideWith((ref) async => true),
    ]);
    c.read(localFeaturesAvailableProvider);
    async.flushMicrotasks();
    for (var i = 0; i < slots.length; i++) {
      c.read(settingsProvider.notifier).setKataSlot(i, slots[i]);
    }
    for (var i = 0; i < start.length; i++) {
      c
          .read(settingsProvider.notifier)
          .setKataSlot(i, start[i], section: KataSection.start);
    }
    for (var i = 0; i < end.length; i++) {
      c
          .read(settingsProvider.notifier)
          .setKataSlot(i, end[i], section: KataSection.end);
    }
    c.read(kataProvider.notifier).arm();
  }

  test('runs one slot per second from the first blow and loops', () {
    fakeAsync((async) {
      setUpContainer(async, ['kick', '', 'punch']);
      final kata = c.read(kataProvider.notifier);
      expect(c.read(kataProvider).armed, isTrue);
      // Switching on with saved slots still shows the window.
      expect(c.read(kataWindowProvider).open, isTrue);
      expect(service.sent, isEmpty);

      kata.onCombatLine(BattleLineKind.yourHit);
      expect(service.sent, ['kick']);
      expect(c.read(kataProvider).slot, 1);

      // Further blows in the same fight don't restart it.
      kata.onCombatLine(BattleLineKind.incomingHit);
      async.elapse(const Duration(seconds: 1));
      expect(service.sent, ['kick']);
      async.elapse(const Duration(seconds: 1));
      expect(service.sent, ['kick', 'punch']);
      async.elapse(const Duration(seconds: 1));
      expect(service.sent, ['kick', 'punch', 'kick']);

      // A kill ends it; the next blow starts again at slot 1.
      kata.onCombatLine(BattleLineKind.resolution);
      expect(c.read(kataProvider).performing, isFalse);
      async.elapse(const Duration(seconds: 3));
      expect(service.sent, ['kick', 'punch', 'kick']);
      kata.onCombatLine(BattleLineKind.yourMiss);
      expect(service.sent.last, 'kick');
      expect(service.sent, hasLength(4));
      c.dispose();
    });
  });

  test('stops when combat goes quiet', () {
    fakeAsync((async) {
      setUpContainer(async, ['kick']);
      c.read(battleStatsProvider.notifier).record(
            const BattleLineMatch(kind: BattleLineKind.yourHit),
          );
      c.read(kataProvider.notifier).onCombatLine(BattleLineKind.yourHit);
      expect(c.read(kataProvider).performing, isTrue);
      async.elapse(BattleStatsNotifier.battleTimeout +
          const Duration(milliseconds: 100));
      expect(c.read(battleStatsProvider), isA<BattleStats>());
      expect(c.read(kataProvider).performing, isFalse);
      final sent = service.sent.length;
      async.elapse(const Duration(seconds: 3));
      expect(service.sent, hasLength(sent));
      c.dispose();
    });
  });

  test('does nothing while off, and refuses to arm with no actions', () {
    fakeAsync((async) {
      setUpContainer(async, []);
      expect(c.read(kataProvider).armed, isFalse);
      c.read(kataProvider.notifier).onCombatLine(BattleLineKind.yourHit);
      async.elapse(const Duration(seconds: 2));
      expect(service.sent, isEmpty);
      expect(c.read(kataWindowProvider).open, isTrue);
      c.dispose();
    });
  });

  test('disarm stops a running Kata', () {
    fakeAsync((async) {
      setUpContainer(async, ['kick']);
      c.read(kataProvider.notifier).onCombatLine(BattleLineKind.yourHit);
      c.read(kataProvider.notifier).disarm();
      async.elapse(const Duration(seconds: 3));
      expect(service.sent, ['kick']);
      expect(c.read(kataProvider).armed, isFalse);
      c.dispose();
    });
  });

  test('Start runs once, Battle loops, End runs once after a kill', () {
    fakeAsync((async) {
      setUpContainer(async, ['kick'],
          start: ['wield axe', 'shout'], end: ['get all from corpse']);
      final kata = c.read(kataProvider.notifier);
      kata.onCombatLine(BattleLineKind.yourHit);
      expect(c.read(kataProvider).section, KataSection.start);
      async.elapse(const Duration(seconds: 3));
      expect(service.sent, ['wield axe', 'shout', 'kick', 'kick']);
      expect(c.read(kataProvider).section, KataSection.battle);

      kata.onCombatLine(BattleLineKind.resolution);
      expect(service.sent.last, 'get all from corpse');
      expect(c.read(kataProvider).finishing, isTrue);
      // A second death line or the quiet timeout doesn't run End again.
      kata.onCombatLine(BattleLineKind.resolution);
      async.elapse(BattleStatsNotifier.battleTimeout);
      expect(service.sent.where((x) => x == 'get all from corpse'),
          hasLength(1));
      expect(c.read(kataProvider).section, isNull);

      // The next fight starts again from Start of Battle.
      kata.onCombatLine(BattleLineKind.incomingHit);
      expect(service.sent.last, 'wield axe');
      c.dispose();
    });
  });

  test('a fight ending during Start goes straight to End', () {
    fakeAsync((async) {
      setUpContainer(async, ['kick'], start: ['a', 'b', 'c'], end: ['z']);
      final kata = c.read(kataProvider.notifier);
      kata.onCombatLine(BattleLineKind.yourHit);
      kata.onCombatLine(BattleLineKind.resolution);
      async.elapse(const Duration(seconds: 3));
      expect(service.sent, ['a', 'z']);
      c.dispose();
    });
  });

  test('arms with only an End action and sends nothing until a fight ends',
      () {
    fakeAsync((async) {
      setUpContainer(async, [], end: ['look']);
      expect(c.read(kataProvider).armed, isTrue);
      final kata = c.read(kataProvider.notifier);
      kata.onCombatLine(BattleLineKind.yourHit);
      async.elapse(const Duration(seconds: 3));
      expect(service.sent, isEmpty);
      kata.onCombatLine(BattleLineKind.resolution);
      expect(service.sent, ['look']);
      c.dispose();
    });
  });

  test('disarm and disconnect never run End of Battle', () {
    fakeAsync((async) {
      setUpContainer(async, ['kick'], end: ['z']);
      c.read(kataProvider.notifier).onCombatLine(BattleLineKind.yourHit);
      c.read(kataProvider.notifier).disarm();
      async.elapse(BattleStatsNotifier.battleTimeout);
      expect(service.sent, ['kick']);
      c.dispose();
    });
  });
}

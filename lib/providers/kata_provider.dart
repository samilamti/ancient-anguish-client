import 'dart:async';
import 'dart:ui' show Offset;

import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/battle_stats.dart';
import '../models/social_panel_state.dart';
import '../services/kata/kata_engine.dart';
import '../services/parser/battle_text_classifier.dart';
import 'alias_provider.dart';
import 'battle_stats_provider.dart';
import 'connection_provider.dart';
import 'local_features_provider.dart';
import 'notification_provider.dart';
import 'settings_provider.dart';
import 'social_panel_provider.dart';

/// What the Katas toggle and window show.
class KataState {
  const KataState({this.armed = false, this.section, this.slot = 0});

  /// Katas are switched on: the next fight runs the sequence.
  final bool armed;

  /// The section running now; `null` between fights.
  final KataSection? section;

  /// The 1-based slot of [section] fired most recently, 0 when none has.
  final int slot;

  /// A fight is on and Start of Battle or Battle is running.
  bool get performing =>
      section == KataSection.start || section == KataSection.battle;

  /// The fight is over and End of Battle is running.
  bool get finishing => section == KataSection.end;
}

/// Katas: a local-only feature (same marker asset as command triggers). The
/// player fills three sections. Once armed, every fight runs Start of Battle
/// once from its first blow, one action a second, then loops Battle until
/// the fight ends, then runs End of Battle once. Never persisted as armed:
/// every launch starts with it off, while the slots themselves are saved in
/// settings.
final kataProvider = NotifierProvider<KataNotifier, KataState>(KataNotifier.new);

class KataNotifier extends Notifier<KataState> {
  static const stepInterval = Duration(seconds: 1);

  KataEngine? _engine;
  Timer? _timer;

  @override
  KataState build() {
    ref.onDispose(() => _timer?.cancel());
    // Backup end of fight: combat output has been quiet for the battle
    // timeout. A kill or death line usually ends it sooner (see [onCombatLine]).
    ref.listen<BattleStats>(battleStatsProvider, (prev, next) {
      if (!next.active) _finishFight();
    });
    return const KataState();
  }

  void toggle() => state.armed ? disarm() : arm();

  void arm() {
    if (state.armed) return;
    if (ref.read(localFeaturesAvailableProvider).value != true) return;
    // The slots stay in view whenever Katas are switched on, like Auto Hunt.
    ref.read(kataWindowProvider.notifier).open();
    if (_engineFromSettings().isEmpty) {
      ref
          .read(appNotificationsProvider.notifier)
          .show('Katas: fill in at least one action first');
      return;
    }
    state = const KataState(armed: true);
  }

  /// Switches Katas off at once. Nothing more is sent, End of Battle
  /// included: turning it off (or losing the connection) is not a fight
  /// ending.
  void disarm({String? reason}) {
    _abort();
    if (!state.armed) return;
    state = const KataState();
    if (reason != null) {
      ref.read(appNotificationsProvider.notifier).show('Katas off: $reason');
    }
  }

  /// One classified combat line. Cheap when Katas are off.
  void onCombatLine(BattleLineKind kind) {
    if (!state.armed) return;
    if (kind == BattleLineKind.resolution) {
      // Somebody died. If more creatures keep fighting, their next blow
      // starts the Kata again from Start of Battle.
      _finishFight();
      return;
    }
    // A blow while End of Battle is still running lets it finish; the
    // next blow after that starts the new fight.
    if (_engine == null && KataEngine.startsFight(kind)) _startFight();
  }

  KataEngine _engineFromSettings() {
    // Read the slots now, so edits made between fights take effect.
    final s = ref.read(settingsProvider);
    return KataEngine(
      start: s.kataStartSlots,
      battle: s.kataSlots,
      end: s.kataEndSlots,
    );
  }

  void _startFight() {
    final engine = _engineFromSettings();
    if (engine.isEmpty) return;
    _engine = engine;
    _fire();
    _timer = Timer.periodic(stepInterval, (_) => _fire());
  }

  void _fire() {
    final engine = _engine;
    if (engine == null) return;
    final step = engine.next();
    if (step == null) {
      if (engine.ended) {
        // End of Battle is done: wait for the next fight.
        _abort();
      } else if (state.section != KataSection.battle) {
        // Start of Battle ran out and Battle is empty: idle until the
        // fight ends, then run End of Battle.
        state = KataState(armed: state.armed, section: KataSection.battle);
      }
      return;
    }
    final command = step.command;
    if (command != null) _send(command);
    state = KataState(armed: true, section: step.section, slot: step.slot);
  }

  /// The fight ended: drop the rest of Start and Battle and run End of
  /// Battle once. A second end signal (the death line, then the quiet
  /// timeout) changes nothing.
  void _finishFight() {
    final engine = _engine;
    if (engine == null || engine.ended) return;
    _timer?.cancel();
    engine.end();
    _fire();
    if (_engine == null) return; // No End of Battle actions.
    _timer = Timer.periodic(stepInterval, (_) => _fire());
  }

  /// Stops at once without sending anything more.
  void _abort() {
    _timer?.cancel();
    _timer = null;
    _engine = null;
    if (state.section != null) state = KataState(armed: state.armed);
  }

  void _send(String command) {
    final service = ref.read(connectionServiceProvider);
    for (final outgoing in ref.read(aliasEngineProvider).expand(command)) {
      if (outgoing.trim().isNotEmpty) service.sendCommand(outgoing);
    }
  }
}

/// The floating Katas window: open or not, and where it was dragged.
/// Session only; a relaunch starts closed at the default spot. Whether it is
/// docked into the Social Windows pane is a saved setting instead
/// ([AppSettings.kataDocked]).
class KataWindowState {
  const KataWindowState({this.open = false, this.position = defaultPosition});

  static const defaultPosition = Offset(48, 96);

  final bool open;
  final Offset position;
}

final kataWindowProvider =
    NotifierProvider<KataWindowNotifier, KataWindowState>(
        KataWindowNotifier.new);

class KataWindowNotifier extends Notifier<KataWindowState> {
  @override
  KataWindowState build() => const KataWindowState();

  /// Brings the Katas into view. When docked it also selects the Katas tab
  /// of the Social Windows pane; the overlay still shows the floating window
  /// wherever that pane can't (Social Windows off, a phone-width screen), so
  /// the Katas are always reachable.
  void open() {
    state = KataWindowState(open: true, position: state.position);
    final settings = ref.read(settingsProvider);
    if (settings.kataDocked && settings.socialWindowsEnabled) {
      ref
          .read(socialPanelProvider.notifier)
          .showTab(SocialWindowsState.kataTab);
    }
  }

  /// Closing only hides the window: an armed Kata keeps working, which is
  /// the point of setting one up.
  void close() => state = KataWindowState(position: state.position);

  void moveBy(Offset delta) => state =
      KataWindowState(open: state.open, position: state.position + delta);

  /// Moves the Katas into the Social Windows pane as a tab.
  void dock() {
    ref.read(settingsProvider.notifier).setKataDocked(true);
    open();
  }

  /// Takes the Katas back out of the Social Windows pane into the floating
  /// window.
  void undock() {
    ref.read(settingsProvider.notifier).setKataDocked(false);
    final panel = ref.read(socialPanelProvider);
    if (panel.activeTab == SocialWindowsState.kataTab) {
      ref.read(socialPanelProvider.notifier).setActiveTab(0);
    }
    state = KataWindowState(open: true, position: state.position);
  }
}

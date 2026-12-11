import '../parser/battle_text_classifier.dart';

/// The three parts of a Kata, in the order a fight runs them.
enum KataSection {
  /// Runs once, one action a second, from the first blow.
  start,

  /// Runs after Start of Battle and loops until the fight ends.
  battle,

  /// Runs once, one action a second, after the fight ends.
  end,
}

/// One action the engine wants sent this second.
class KataStep {
  const KataStep(this.section, this.slot, this.command);

  final KataSection section;

  /// 1-based slot within [section].
  final int slot;

  /// `null` for an empty slot: a second of doing nothing.
  final String? command;
}

/// Steps through a Kata: Start of Battle once, then Battle looping for as
/// long as the fight lasts, then End of Battle once after it.
///
/// Pure and clock-free: the caller asks for the next step once a second and
/// decides when a fight starts and ends. Empty slots are real seconds of
/// doing nothing, except the empty slots after the last action in each
/// section, which are dropped so a three-action Battle loops every three
/// seconds rather than ten.
class KataEngine {
  KataEngine({
    List<String> start = const [],
    List<String> battle = const [],
    List<String> end = const [],
  })  : _start = _trim(start),
        _battle = _trim(battle),
        _end = _trim(end);

  final List<String> _start;
  final List<String> _battle;
  final List<String> _end;

  KataSection _section = KataSection.start;
  int _step = 0;
  bool _ended = false;

  /// Every section is empty: nothing to run.
  bool get isEmpty => _start.isEmpty && _battle.isEmpty && _end.isEmpty;

  /// Seconds in one pass through the Battle loop.
  int get battleLength => _battle.length;

  /// Whether [end] has been called.
  bool get ended => _ended;

  /// End of Battle has run to its last slot (or has none): the engine is
  /// spent and the next fight needs a fresh one.
  bool get finished => _ended && _step >= _end.length;

  /// The step for this second, then moves on. During the fight it is Start
  /// of Battle until that runs out, then Battle, wrapping to its slot 1. Once
  /// [end] is called it is End of Battle, and `null` after the last of those.
  /// Also `null` while fighting with an empty Battle section: there is
  /// nothing to repeat, so the caller just waits for the fight to end.
  KataStep? next() {
    if (_section == KataSection.start && _step >= _start.length) {
      _section = KataSection.battle;
      _step = 0;
    }
    final List<String> slots = switch (_section) {
      KataSection.start => _start,
      KataSection.battle => _battle,
      KataSection.end => _end,
    };
    if (_step >= slots.length) return null;
    final command = slots[_step];
    final step = KataStep(_section, _step + 1, command.isEmpty ? null : command);
    _step = _section == KataSection.battle
        ? (_step + 1) % slots.length
        : _step + 1;
    return step;
  }

  /// The fight is over: whatever was left of Start or Battle is dropped and
  /// [next] runs End of Battle from its slot 1. Calling it twice is harmless.
  void end() {
    if (_ended) return;
    _ended = true;
    _section = KataSection.end;
    _step = 0;
  }

  static List<String> _trim(List<String> slots) {
    final cleaned = [for (final s in slots) s.trim()];
    var end = cleaned.length;
    while (end > 0 && cleaned[end - 1].isEmpty) {
      end--;
    }
    return List.unmodifiable(cleaned.sublist(0, end));
  }

  /// Whether [kind] means the player is in an exchange of blows. Only blows
  /// you deal or take start a Kata: watching a pet or another player fight,
  /// or an `HP:`/`SP:` line on its own, does not.
  static bool startsFight(BattleLineKind kind) => switch (kind) {
        BattleLineKind.yourHit ||
        BattleLineKind.yourMiss ||
        BattleLineKind.incomingHit ||
        BattleLineKind.incomingMiss =>
          true,
        _ => false,
      };
}

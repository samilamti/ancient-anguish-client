import 'dart:convert';

import 'package:flutter/foundation.dart' show debugPrint;
import 'package:flutter/services.dart' show SmartDashesType, SmartQuotesType;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/battle_filter_mode.dart';
import '../models/line_spacing.dart';
import '../models/quick_command.dart';
import '../models/timestamp_mode.dart';
import '../services/kata/kata_engine.dart' show KataSection;
import '../services/logging/log_service.dart';
import 'storage_provider.dart';

/// Application settings state.
class AppSettings {
  final double fontSize;
  final String fontFamily;
  final String themeMode; // 'rpg', 'classic', 'highContrast', 'paper', 'custom'
  final String? customPromptPattern;
  final bool loggingEnabled;
  final bool quickCommandsVisible;
  final bool useDPad; // true = compass D-Pad, false = quick command buttons
  final Map<String, int> customThemeColors;
  final bool socialWindowsEnabled; // desktop-only floating chat/tell panels
  final bool gagSocialFromTerminal; // hide social messages from main terminal
  final bool emojiParsingEnabled; // replace text emoticons with emoji
  final int inputWrapWidth; // 0 = disabled, otherwise wrap input at N chars
  final Set<String> enabledPromptElements; // active prompt tokens
  final bool isDonator; // gates donator-only prompt elements in UI
  final List<QuickCommand> quickCommands; // user-configurable mobile shortcuts
  final bool hideKeyboardOnMobile; // suppress autofocus + dismiss after send
  final TimestampMode timestampMode; // HH:MM column in social message rows
  final bool emojiMapsEnabled; // swap ASCII map tiles for emoji
  final bool sheetsEnabled; // render skills/score/shop output as widgets
  final bool achievementsEnabled; // Achievements tab in the social windows
  final BattleFilterMode battleFilterMode; // how combat spam reaches the buffer
  final LineSpacing lineSpacing; // extra leading between terminal lines
  final bool compassEnabled; // desktop-only navigation compass overlay
  final bool mobileAutoCorrectEnabled; // soft-keyboard autocorrect/suggestions
  final List<String> pinnedAliasIds; // up to 3 alias IDs shown as D-Pad quick slots
  final List<String> pinnedTargets; // user-pinned targets shown atop the Kill picker
  final Map<String, List<String>>
      killAliasSteps; // normalized target → ordered combat steps (Kill picker "Customise")
  final List<String>
      ignoredKillTargets; // words that must never render as red kill links
  final bool playModeEnabled; // keyboard play mode (WASD, action bar) on
  final bool playModeKeyOverlay; // flash each play-mode key and its command
  final List<String?> actionBarAliasIds; // 10 play-mode slots → alias IDs
  final List<String?> actionBarCommands; // commands typed in play mode, auto-slotted
  final List<String> autoHuntTargets; // Auto Hunt: creatures to kill (local only)
  final List<String> autoHuntAvoid; // Auto Hunt: creatures to walk away from
  final int autoHuntStepSeconds; // Auto Hunt: pause between rooms
  final List<String> kataSlots; // Katas: 10 Battle actions, one per second, looping (local only)
  final List<String> kataStartSlots; // Katas: Start of Battle, run once
  final List<String> kataEndSlots; // Katas: End of Battle, run once
  final bool kataDocked; // Katas window lives as a tab in the Social Windows pane
  final bool autoHuntDocked; // Auto Hunt window lives as a tab in the Social Windows pane

  /// Auto Hunt's starting avoid list.
  static const List<String> defaultAutoHuntAvoid = ['hill giant'];

  /// Maximum number of alias rules that can be pinned to the D-Pad's
  /// quick-slot column at once.
  static const int maxPinnedAliases = 3;

  static const Set<String> defaultPromptElements = {
    'HP', 'MAXHP', 'SP', 'MAXSP', 'XCOORD', 'YCOORD',
  };

  /// Normalizes a free-text target name to a single lower-case keyword phrase
  /// (trimmed, internal whitespace collapsed) so it can be appended to
  /// `kill ` directly and used as a stable key for pins and kill-alias steps.
  static String normalizeTarget(String target) =>
      target.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');

  static const Map<String, int> defaultCustomColors = {
    'primary': 0xFFD4A057,
    'secondary': 0xFF8B4513,
    'surface': 0xFF2A1810,
    'onSurface': 0xFFE8D5B7,
    'background': 0xFF1A1A2E,
  };

  const AppSettings({
    this.fontSize = 14.0,
    this.fontFamily = 'JetBrainsMono',
    this.themeMode = 'rpg',
    this.customPromptPattern,
    this.loggingEnabled = false,
    this.quickCommandsVisible = true,
    this.useDPad = true,
    this.customThemeColors = defaultCustomColors,
    this.socialWindowsEnabled = true,
    this.gagSocialFromTerminal = true,
    this.emojiParsingEnabled = true,
    this.inputWrapWidth = 0,
    this.enabledPromptElements = defaultPromptElements,
    this.isDonator = false,
    this.quickCommands = QuickCommand.defaults,
    this.hideKeyboardOnMobile = true,
    this.timestampMode = TimestampMode.show,
    this.emojiMapsEnabled = false,
    this.sheetsEnabled = true,
    this.achievementsEnabled = true,
    this.battleFilterMode = BattleFilterMode.off,
    this.lineSpacing = LineSpacing.none,
    this.compassEnabled = true,
    this.mobileAutoCorrectEnabled = false,
    this.pinnedAliasIds = const [],
    this.pinnedTargets = const [],
    this.killAliasSteps = const {},
    this.ignoredKillTargets = const [],
    this.playModeEnabled = false,
    this.playModeKeyOverlay = true,
    this.actionBarAliasIds = emptyActionBar,
    this.actionBarCommands = emptyActionBar,
    this.autoHuntTargets = const [],
    this.autoHuntAvoid = defaultAutoHuntAvoid,
    this.autoHuntStepSeconds = 6,
    this.kataSlots = emptyKata,
    this.kataStartSlots = emptyKataOnce,
    this.kataEndSlots = emptyKataOnce,
    this.kataDocked = false,
    this.autoHuntDocked = false,
  });

  /// Number of Battle slots (one action per second of a fight).
  static const int kataSlotCount = 10;

  /// Number of Start of Battle and of End of Battle slots.
  static const int kataOnceSlotCount = 5;

  static const List<String> emptyKata = ['', '', '', '', '', '', '', '', '', ''];
  static const List<String> emptyKataOnce = ['', '', '', '', ''];

  /// Number of action-bar slots (keys 1…9, 0).
  static const int actionBarSlots = 10;

  static const List<String?> emptyActionBar = [
    null, null, null, null, null, null, null, null, null, null,
  ];

  AppSettings copyWith({
    double? fontSize,
    String? fontFamily,
    String? themeMode,
    String? customPromptPattern,
    bool? loggingEnabled,
    bool? quickCommandsVisible,
    bool? useDPad,
    Map<String, int>? customThemeColors,
    bool? socialWindowsEnabled,
    bool? gagSocialFromTerminal,
    bool? emojiParsingEnabled,
    int? inputWrapWidth,
    Set<String>? enabledPromptElements,
    bool? isDonator,
    List<QuickCommand>? quickCommands,
    bool? hideKeyboardOnMobile,
    TimestampMode? timestampMode,
    bool? emojiMapsEnabled,
    bool? sheetsEnabled,
    bool? achievementsEnabled,
    BattleFilterMode? battleFilterMode,
    LineSpacing? lineSpacing,
    bool? compassEnabled,
    bool? mobileAutoCorrectEnabled,
    List<String>? pinnedAliasIds,
    List<String>? pinnedTargets,
    Map<String, List<String>>? killAliasSteps,
    List<String>? ignoredKillTargets,
    bool? playModeEnabled,
    bool? playModeKeyOverlay,
    List<String?>? actionBarAliasIds,
    List<String?>? actionBarCommands,
    List<String>? autoHuntTargets,
    List<String>? autoHuntAvoid,
    int? autoHuntStepSeconds,
    List<String>? kataSlots,
    List<String>? kataStartSlots,
    List<String>? kataEndSlots,
    bool? kataDocked,
    bool? autoHuntDocked,
  }) {
    return AppSettings(
      fontSize: fontSize ?? this.fontSize,
      fontFamily: fontFamily ?? this.fontFamily,
      themeMode: themeMode ?? this.themeMode,
      customPromptPattern: customPromptPattern ?? this.customPromptPattern,
      loggingEnabled: loggingEnabled ?? this.loggingEnabled,
      quickCommandsVisible: quickCommandsVisible ?? this.quickCommandsVisible,
      useDPad: useDPad ?? this.useDPad,
      customThemeColors: customThemeColors ?? this.customThemeColors,
      socialWindowsEnabled:
          socialWindowsEnabled ?? this.socialWindowsEnabled,
      gagSocialFromTerminal:
          gagSocialFromTerminal ?? this.gagSocialFromTerminal,
      emojiParsingEnabled:
          emojiParsingEnabled ?? this.emojiParsingEnabled,
      inputWrapWidth: inputWrapWidth ?? this.inputWrapWidth,
      enabledPromptElements:
          enabledPromptElements ?? this.enabledPromptElements,
      isDonator: isDonator ?? this.isDonator,
      quickCommands: quickCommands ?? this.quickCommands,
      hideKeyboardOnMobile:
          hideKeyboardOnMobile ?? this.hideKeyboardOnMobile,
      timestampMode: timestampMode ?? this.timestampMode,
      emojiMapsEnabled: emojiMapsEnabled ?? this.emojiMapsEnabled,
      sheetsEnabled: sheetsEnabled ?? this.sheetsEnabled,
      achievementsEnabled: achievementsEnabled ?? this.achievementsEnabled,
      battleFilterMode: battleFilterMode ?? this.battleFilterMode,
      lineSpacing: lineSpacing ?? this.lineSpacing,
      compassEnabled: compassEnabled ?? this.compassEnabled,
      mobileAutoCorrectEnabled:
          mobileAutoCorrectEnabled ?? this.mobileAutoCorrectEnabled,
      pinnedAliasIds: pinnedAliasIds ?? this.pinnedAliasIds,
      pinnedTargets: pinnedTargets ?? this.pinnedTargets,
      killAliasSteps: killAliasSteps ?? this.killAliasSteps,
      ignoredKillTargets: ignoredKillTargets ?? this.ignoredKillTargets,
      playModeEnabled: playModeEnabled ?? this.playModeEnabled,
      playModeKeyOverlay: playModeKeyOverlay ?? this.playModeKeyOverlay,
      actionBarAliasIds: actionBarAliasIds ?? this.actionBarAliasIds,
      actionBarCommands: actionBarCommands ?? this.actionBarCommands,
      autoHuntTargets: autoHuntTargets ?? this.autoHuntTargets,
      autoHuntAvoid: autoHuntAvoid ?? this.autoHuntAvoid,
      autoHuntStepSeconds: autoHuntStepSeconds ?? this.autoHuntStepSeconds,
      kataSlots: kataSlots ?? this.kataSlots,
      kataStartSlots: kataStartSlots ?? this.kataStartSlots,
      kataEndSlots: kataEndSlots ?? this.kataEndSlots,
      kataDocked: kataDocked ?? this.kataDocked,
      autoHuntDocked: autoHuntDocked ?? this.autoHuntDocked,
    );
  }

  /// Serializes settings to JSON.
  Map<String, dynamic> toJson() => {
        'fontSize': fontSize,
        'fontFamily': fontFamily,
        'themeMode': themeMode,
        if (customPromptPattern != null)
          'customPromptPattern': customPromptPattern,
        'loggingEnabled': loggingEnabled,
        'quickCommandsVisible': quickCommandsVisible,
        'useDPad': useDPad,
        'customThemeColors': customThemeColors,
        'socialWindowsEnabled': socialWindowsEnabled,
        'gagSocialFromTerminal': gagSocialFromTerminal,
        'emojiParsingEnabled': emojiParsingEnabled,
        'inputWrapWidth': inputWrapWidth,
        'enabledPromptElements': enabledPromptElements.toList(),
        'isDonator': isDonator,
        'quickCommands':
            quickCommands.map((c) => c.toJson()).toList(growable: false),
        'hideKeyboardOnMobile': hideKeyboardOnMobile,
        'timestampMode': timestampMode.storageKey,
        'emojiMapsEnabled': emojiMapsEnabled,
        'sheetsEnabled': sheetsEnabled,
        'achievementsEnabled': achievementsEnabled,
        'battleFilterMode': battleFilterMode.storageKey,
        'lineSpacing': lineSpacing.storageKey,
        'compassEnabled': compassEnabled,
        'mobileAutoCorrectEnabled': mobileAutoCorrectEnabled,
        'pinnedAliasIds': pinnedAliasIds,
        'pinnedTargets': pinnedTargets,
        'killAliasSteps': killAliasSteps,
        'ignoredKillTargets': ignoredKillTargets,
        'playModeEnabled': playModeEnabled,
        'playModeKeyOverlay': playModeKeyOverlay,
        'actionBarAliasIds': actionBarAliasIds,
        'actionBarCommands': actionBarCommands,
        'autoHuntTargets': autoHuntTargets,
        'autoHuntAvoid': autoHuntAvoid,
        'autoHuntStepSeconds': autoHuntStepSeconds,
        'kataSlots': kataSlots,
        'kataStartSlots': kataStartSlots,
        'kataEndSlots': kataEndSlots,
        'kataDocked': kataDocked,
        'autoHuntDocked': autoHuntDocked,
      };

  /// Deserializes settings from JSON, with defaults for missing fields.
  factory AppSettings.fromJson(Map<String, dynamic> json) {
    return AppSettings(
      fontSize: (json['fontSize'] as num?)?.toDouble() ?? 14.0,
      fontFamily: json['fontFamily'] as String? ?? 'JetBrainsMono',
      themeMode: json['themeMode'] as String? ?? 'rpg',
      customPromptPattern: json['customPromptPattern'] as String?,
      loggingEnabled: json['loggingEnabled'] as bool? ?? false,
      quickCommandsVisible: json['quickCommandsVisible'] as bool? ?? true,
      useDPad: json['useDPad'] as bool? ?? true,
      customThemeColors: json['customThemeColors'] != null
          ? Map<String, int>.from(json['customThemeColors'] as Map)
          : defaultCustomColors,
      socialWindowsEnabled: json['socialWindowsEnabled'] as bool? ?? true,
      gagSocialFromTerminal: json['gagSocialFromTerminal'] as bool? ?? true,
      emojiParsingEnabled: json['emojiParsingEnabled'] as bool? ?? true,
      inputWrapWidth: json['inputWrapWidth'] as int? ?? 0,
      enabledPromptElements: json['enabledPromptElements'] != null
          ? Set<String>.from(json['enabledPromptElements'] as List)
          : defaultPromptElements,
      isDonator: json['isDonator'] as bool? ?? false,
      quickCommands: json['quickCommands'] != null
          ? (json['quickCommands'] as List)
              .map((e) => QuickCommand.fromJson(e as Map<String, dynamic>))
              .where((c) => c.id != 'default_look')
              .toList()
          : QuickCommand.defaults,
      hideKeyboardOnMobile: json['hideKeyboardOnMobile'] as bool? ?? true,
      timestampMode:
          TimestampMode.fromStorageKey(json['timestampMode'] as String?),
      emojiMapsEnabled: json['emojiMapsEnabled'] as bool? ?? false,
      sheetsEnabled: json['sheetsEnabled'] as bool? ?? true,
      achievementsEnabled: json['achievementsEnabled'] as bool? ?? true,
      battleFilterMode:
          BattleFilterMode.fromStorageKey(json['battleFilterMode'] as String?),
      lineSpacing: LineSpacing.fromStorageKey(json['lineSpacing'] as String?),
      compassEnabled: json['compassEnabled'] as bool? ?? true,
      mobileAutoCorrectEnabled:
          json['mobileAutoCorrectEnabled'] as bool? ?? false,
      pinnedAliasIds: json['pinnedAliasIds'] != null
          ? List<String>.from(json['pinnedAliasIds'] as List)
          : const [],
      pinnedTargets: json['pinnedTargets'] != null
          ? List<String>.from(json['pinnedTargets'] as List)
          : const [],
      killAliasSteps: json['killAliasSteps'] != null
          ? (json['killAliasSteps'] as Map).map(
              (k, v) => MapEntry(k as String, List<String>.from(v as List)),
            )
          : const {},
      ignoredKillTargets: json['ignoredKillTargets'] != null
          ? List<String>.from(json['ignoredKillTargets'] as List)
          : const [],
      playModeEnabled: json['playModeEnabled'] as bool? ?? false,
      playModeKeyOverlay: json['playModeKeyOverlay'] as bool? ?? true,
      actionBarAliasIds: _actionBarFromJson(json['actionBarAliasIds']),
      actionBarCommands: _actionBarFromJson(json['actionBarCommands']),
      autoHuntTargets: json['autoHuntTargets'] != null
          ? List<String>.unmodifiable(
              List<String>.from(json['autoHuntTargets'] as List))
          : const [],
      // A saved empty list stays empty: the player cleared the default.
      autoHuntAvoid: json['autoHuntAvoid'] != null
          ? List<String>.unmodifiable(
              List<String>.from(json['autoHuntAvoid'] as List))
          : defaultAutoHuntAvoid,
      autoHuntStepSeconds:
          (json['autoHuntStepSeconds'] as num?)?.toInt().clamp(2, 60) ?? 6,
      kataSlots: _kataFromJson(json['kataSlots'], kataSlotCount),
      kataStartSlots: _kataFromJson(json['kataStartSlots'], kataOnceSlotCount),
      kataEndSlots: _kataFromJson(json['kataEndSlots'], kataOnceSlotCount),
      kataDocked: json['kataDocked'] as bool? ?? false,
      autoHuntDocked: json['autoHuntDocked'] as bool? ?? false,
    );
  }

  /// Reads a Kata section back as exactly [count] strings.
  static List<String> _kataFromJson(Object? raw, int count) {
    return List<String>.unmodifiable([
      for (var i = 0; i < count; i++)
        raw is List && i < raw.length && raw[i] is String
            ? (raw[i] as String).trim()
            : '',
    ]);
  }

  /// The saved slots of one Kata section.
  List<String> kataSection(KataSection section) => switch (section) {
        KataSection.start => kataStartSlots,
        KataSection.battle => kataSlots,
        KataSection.end => kataEndSlots,
      };

  /// Reads a slot list back as exactly [actionBarSlots] entries.
  static List<String?> _actionBarFromJson(Object? raw) {
    if (raw is! List) return emptyActionBar;
    return List<String?>.unmodifiable([
      for (var i = 0; i < actionBarSlots; i++)
        i < raw.length ? raw[i] as String? : null,
    ]);
  }

  /// TextField properties driven by [mobileAutoCorrectEnabled].
  /// Use like: `TextField(autocorrect: s.mobileInput.autocorrect, …)`.
  ({
    bool autocorrect,
    bool enableSuggestions,
    SmartDashesType smartDashesType,
    SmartQuotesType smartQuotesType,
  }) get mobileInput => mobileAutoCorrectEnabled
      ? (
          autocorrect: true,
          enableSuggestions: true,
          smartDashesType: SmartDashesType.enabled,
          smartQuotesType: SmartQuotesType.enabled,
        )
      : (
          autocorrect: false,
          enableSuggestions: false,
          smartDashesType: SmartDashesType.disabled,
          smartQuotesType: SmartQuotesType.disabled,
        );
}

/// Provides application settings.
final settingsProvider =
    NotifierProvider<SettingsNotifier, AppSettings>(SettingsNotifier.new);

class SettingsNotifier extends Notifier<AppSettings> {
  static const _fileName = 'settings.json';

  @override
  AppSettings build() => const AppSettings();

  /// Loads settings from storage. Called by [appInitProvider] at startup.
  void loadFromJson(Map<String, dynamic> json) {
    state = AppSettings.fromJson(json);
  }

  /// Screenshot/demo hook: forces the presentation settings a store capture
  /// depends on, without persisting them. The capturing device may carry
  /// months-old settings (a different theme, the compass switched off), and
  /// shots taken across macOS / iPhone / iPad / Android have to match.
  ///
  /// Safe to call synchronously after startup: settings are loaded by
  /// `appInitProvider` before `home:` builds, so there is no in-flight read
  /// to clobber this the way there is for command history and link rules.
  ///
  /// `--dart-define=AA_DEMO_THEME=paper` captures another theme instead.
  void applyDemoPresentation() {
    state = state.copyWith(
      themeMode: const String.fromEnvironment('AA_DEMO_THEME',
          defaultValue: 'rpg'),
      compassEnabled: true,
    );
  }

  void setFontSize(double size) {
    state = state.copyWith(fontSize: size.clamp(8.0, 32.0));
    _saveSettings();
  }

  void setThemeMode(String mode) {
    state = state.copyWith(themeMode: mode);
    _saveSettings();
  }

  void setCustomPromptPattern(String? pattern) {
    state = state.copyWith(customPromptPattern: pattern);
    _saveSettings();
  }

  void toggleQuickCommands() {
    state = state.copyWith(quickCommandsVisible: !state.quickCommandsVisible);
    _saveSettings();
  }

  void toggleDPad() {
    state = state.copyWith(useDPad: !state.useDPad);
    _saveSettings();
  }

  void setCustomThemeColor(String key, int colorValue) {
    final updated = Map<String, int>.from(state.customThemeColors);
    updated[key] = colorValue;
    state = state.copyWith(customThemeColors: updated);
    _saveSettings();
  }

  void toggleSocialWindows() {
    state = state.copyWith(socialWindowsEnabled: !state.socialWindowsEnabled);
    _saveSettings();
  }

  void toggleGagSocial() {
    state =
        state.copyWith(gagSocialFromTerminal: !state.gagSocialFromTerminal);
    _saveSettings();
  }

  void setInputWrapWidth(int width) {
    state = state.copyWith(inputWrapWidth: width.clamp(0, 200));
    _saveSettings();
  }

  void toggleEmojiParsing() {
    state = state.copyWith(emojiParsingEnabled: !state.emojiParsingEnabled);
    _saveSettings();
  }

  void toggleEmojiMaps() {
    state = state.copyWith(emojiMapsEnabled: !state.emojiMapsEnabled);
    _saveSettings();
  }

  void toggleSheets() {
    state = state.copyWith(sheetsEnabled: !state.sheetsEnabled);
    _saveSettings();
  }

  void toggleAchievements() {
    state = state.copyWith(achievementsEnabled: !state.achievementsEnabled);
    _saveSettings();
  }

  void setBattleFilterMode(BattleFilterMode mode) {
    state = state.copyWith(battleFilterMode: mode);
    _saveSettings();
  }

  void setLineSpacing(LineSpacing spacing) {
    state = state.copyWith(lineSpacing: spacing);
    _saveSettings();
  }

  void toggleCompass() {
    state = state.copyWith(compassEnabled: !state.compassEnabled);
    _saveSettings();
  }

  void setEnabledPromptElements(Set<String> elements) {
    // Ensure core elements are always present.
    final withCore = {
      ...elements,
      ...AppSettings.defaultPromptElements,
    };
    state = state.copyWith(enabledPromptElements: withCore);
    _saveSettings();
  }

  void toggleDonator() {
    state = state.copyWith(isDonator: !state.isDonator);
    _saveSettings();
  }

  void setQuickCommands(List<QuickCommand> commands) {
    state = state.copyWith(quickCommands: List.unmodifiable(commands));
    _saveSettings();
  }

  void toggleHideKeyboardOnMobile() {
    state = state.copyWith(hideKeyboardOnMobile: !state.hideKeyboardOnMobile);
    _saveSettings();
  }

  /// Toggles whether [aliasId] is pinned to the D-Pad's quick-slot column.
  /// Pinning a fourth alias bumps the oldest pin out (FIFO) so the list
  /// never exceeds [AppSettings.maxPinnedAliases]. Returns the new pin
  /// state for the alias (true = pinned, false = unpinned).
  bool toggleAliasPin(String aliasId) {
    final current = [...state.pinnedAliasIds];
    final wasPinned = current.remove(aliasId);
    final bool nowPinned;
    if (wasPinned) {
      nowPinned = false;
    } else {
      current.add(aliasId);
      while (current.length > AppSettings.maxPinnedAliases) {
        current.removeAt(0);
      }
      nowPinned = true;
    }
    state = state.copyWith(pinnedAliasIds: List.unmodifiable(current));
    _saveSettings();
    return nowPinned;
  }

  /// Pins a manually-entered target to the top of the Kill picker, persisted
  /// across sessions. Re-pinning an existing target moves it back to the top.
  /// Blank input is ignored.
  void addPinnedTarget(String target) {
    final normalized = AppSettings.normalizeTarget(target);
    if (normalized.isEmpty) return;
    final current = [...state.pinnedTargets]..remove(normalized);
    current.insert(0, normalized);
    state = state.copyWith(pinnedTargets: List.unmodifiable(current));
    _saveSettings();
  }

  /// Removes [target] from the pinned-targets list, if present.
  void removePinnedTarget(String target) {
    final normalized = AppSettings.normalizeTarget(target);
    if (!state.pinnedTargets.contains(normalized)) return;
    final current = [...state.pinnedTargets]..remove(normalized);
    state = state.copyWith(pinnedTargets: List.unmodifiable(current));
    _saveSettings();
  }

  /// Returns the saved combat steps for [target] (empty if none), using the
  /// same normalization as pins so the Kill picker's "Customise" editor can
  /// reliably round-trip its rows.
  List<String> killAliasStepsFor(String target) {
    final key = AppSettings.normalizeTarget(target);
    return state.killAliasSteps[key] ?? const [];
  }

  /// Persists the ordered combat [steps] designed for [target]. An empty list
  /// clears the entry. Keyed by the normalized target name.
  void setKillAliasSteps(String target, List<String> steps) {
    final key = AppSettings.normalizeTarget(target);
    if (key.isEmpty) return;
    final updated = Map<String, List<String>>.from(state.killAliasSteps);
    if (steps.isEmpty) {
      updated.remove(key);
    } else {
      updated[key] = List.unmodifiable(steps);
    }
    state = state.copyWith(killAliasSteps: Map.unmodifiable(updated));
    _saveSettings();
  }

  /// Suppresses the reddish `kill <target>` link for [target] everywhere in the
  /// terminal — the runtime counterpart to `RoomLineClassifier`'s compile-time
  /// blocklists, and the escape hatch for a false positive the blocklists
  /// haven't learned yet. Kept alphabetical so the review list reads sensibly.
  ///
  /// Only link rendering is affected: the target stays available in the Kill
  /// picker, since "don't paint this red" isn't "I can never attack this".
  void addIgnoredKillTarget(String target) {
    final normalized = AppSettings.normalizeTarget(target);
    if (normalized.isEmpty) return;
    if (state.ignoredKillTargets.contains(normalized)) return;
    final current = [...state.ignoredKillTargets, normalized]..sort();
    state = state.copyWith(ignoredKillTargets: List.unmodifiable(current));
    _saveSettings();
  }

  /// Restores kill links for [target].
  void removeIgnoredKillTarget(String target) {
    final normalized = AppSettings.normalizeTarget(target);
    if (!state.ignoredKillTargets.contains(normalized)) return;
    final current = [...state.ignoredKillTargets]..remove(normalized);
    state = state.copyWith(ignoredKillTargets: List.unmodifiable(current));
    _saveSettings();
  }

  void setPlayModeEnabled(bool enabled) {
    if (state.playModeEnabled == enabled) return;
    state = state.copyWith(playModeEnabled: enabled);
    _saveSettings();
  }

  /// Auto Hunt's target list. Entries are normalized like kill targets.
  void setAutoHuntTargets(List<String> targets) {
    state = state.copyWith(autoHuntTargets: _normalizedList(targets));
    _saveSettings();
  }

  /// Auto Hunt's avoid list.
  void setAutoHuntAvoid(List<String> avoid) {
    state = state.copyWith(autoHuntAvoid: _normalizedList(avoid));
    _saveSettings();
  }

  /// One Kata slot; an empty string leaves that second idle.
  void setKataSlot(int index, String command,
      {KataSection section = KataSection.battle}) {
    final current = state.kataSection(section);
    if (index < 0 || index >= current.length) return;
    final trimmed = command.trim();
    if (current[index] == trimmed) return;
    final slots = List<String>.unmodifiable([...current]..[index] = trimmed);
    state = switch (section) {
      KataSection.start => state.copyWith(kataStartSlots: slots),
      KataSection.battle => state.copyWith(kataSlots: slots),
      KataSection.end => state.copyWith(kataEndSlots: slots),
    };
    _saveSettings();
  }

  /// Whether the Auto Hunt window lives as a tab in the Social Windows pane.
  void setAutoHuntDocked(bool docked) {
    if (state.autoHuntDocked == docked) return;
    state = state.copyWith(autoHuntDocked: docked);
    _saveSettings();
  }

  /// Whether the Katas window lives as a tab in the Social Windows pane.
  void setKataDocked(bool docked) {
    if (state.kataDocked == docked) return;
    state = state.copyWith(kataDocked: docked);
    _saveSettings();
  }

  void setAutoHuntStepSeconds(int seconds) {
    final clamped = seconds.clamp(2, 60);
    if (state.autoHuntStepSeconds == clamped) return;
    state = state.copyWith(autoHuntStepSeconds: clamped);
    _saveSettings();
  }

  static List<String> _normalizedList(List<String> raw) {
    final out = <String>[];
    for (final entry in raw) {
      final n = entry.trim().toLowerCase().replaceAll(RegExp(r'\s+'), ' ');
      if (n.isNotEmpty && !out.contains(n)) out.add(n);
    }
    return List.unmodifiable(out);
  }

  void setPlayModeKeyOverlay(bool enabled) {
    if (state.playModeKeyOverlay == enabled) return;
    state = state.copyWith(playModeKeyOverlay: enabled);
    _saveSettings();
  }

  /// Points action-bar [slot] (0-based) at [aliasId], or empties it. Either
  /// way it replaces an auto-added command in that slot.
  void setActionBarSlot(int slot, String? aliasId) {
    if (slot < 0 || slot >= AppSettings.actionBarSlots) return;
    final next = [...state.actionBarAliasIds];
    next[slot] = aliasId;
    final commands = [...state.actionBarCommands];
    commands[slot] = null;
    state = state.copyWith(
      actionBarAliasIds: List.unmodifiable(next),
      actionBarCommands: List.unmodifiable(commands),
    );
    _saveSettings();
  }

  /// Puts a command typed in play mode into the first free slot. Skipped
  /// when it is already on the bar or every slot is taken; slots the player
  /// assigned an alias to are never touched. Returns the slot used, or null.
  int? autoAddActionBarCommand(String command, {Set<String> onBar = const {}}) {
    final cmd = command.trim();
    if (cmd.isEmpty) return null;
    final commands = [...state.actionBarCommands];
    if (commands.contains(cmd) || onBar.contains(cmd)) return null;
    for (var i = 0; i < AppSettings.actionBarSlots; i++) {
      if (state.actionBarAliasIds[i] != null || commands[i] != null) continue;
      commands[i] = cmd;
      state = state.copyWith(actionBarCommands: List.unmodifiable(commands));
      _saveSettings();
      return i;
    }
    return null;
  }

  void toggleMobileAutoCorrect() {
    state = state.copyWith(
      mobileAutoCorrectEnabled: !state.mobileAutoCorrectEnabled,
    );
    _saveSettings();
  }

  void setTimestampMode(TimestampMode mode) {
    state = state.copyWith(timestampMode: mode);
    _saveSettings();
  }

  /// Cycles: show → showOnHover → hide → show.
  void cycleTimestampMode() {
    setTimestampMode(state.timestampMode.next);
  }

  Future<void> toggleLogging() async {
    final logService = ref.read(logServiceProvider);
    if (state.loggingEnabled) {
      await logService.stopLogging();
    } else {
      await logService.startLogging(ref.read(storageServiceProvider));
    }
    state = state.copyWith(loggingEnabled: !state.loggingEnabled);
    _saveSettings();
  }

  /// Persists current settings to `settings.json` (fire-and-forget).
  void _saveSettings() {
    _saveSettingsAsync();
  }

  Future<void> _saveSettingsAsync() async {
    try {
      final storage = ref.read(storageServiceProvider);
      final json = jsonEncode(state.toJson());
      await storage.writeFile(_fileName, json);
    } catch (e) {
      debugPrint('SettingsNotifier._saveSettings: $e');
    }
  }
}

/// Provides the [LogService] singleton.
final logServiceProvider = Provider<LogService>((ref) {
  final service = LogService();
  ref.onDispose(() => service.dispose());
  return service;
});

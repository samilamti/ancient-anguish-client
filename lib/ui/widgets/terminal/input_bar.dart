import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../providers/alias_provider.dart';
import '../../../providers/connection_provider.dart'
    show connectionServiceProvider, commandHistoryProvider, inputFocusProvider,
    inputControllerProvider, terminalBufferProvider;
import '../../../providers/game_state_provider.dart';
import '../../../providers/login_provider.dart'
    show loginProvider, LoginPromptDetected;
import '../../../providers/command_trigger_provider.dart'
    show userActivityTrackerProvider;
import '../../../providers/local_features_provider.dart';
import '../../../providers/completion_rules_provider.dart';
import '../../../providers/notification_provider.dart';
import '../../../providers/play_mode_provider.dart';
import '../../../providers/recent_words_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/social_panel_provider.dart';
import '../../../providers/speed_walk_provider.dart';
import '../../../models/social_panel_state.dart';
import '../../screens/alias_settings_screen.dart' show openAliasEditor;
import '../../screens/text_link_rules_screen.dart'
    show RuleListKind, openTextLinkRuleEditor;
import '../../../models/alias_rule.dart';
import '../../../services/alias/alias_command.dart';
import '../../../services/command_counterparts.dart';
import '../../../services/command_loops.dart';
import '../../../services/repeat_command.dart';
import '../../../services/speedwalk/speed_walk.dart';
import '../../../services/parser/emoji_parser.dart';
import 'action_bar.dart' show autoAddTypedCommand;
import 'play_mode.dart';

/// The command input bar at the bottom of the terminal.
///
/// Supports:
/// - Sending commands with Enter key or send button.
/// - Command history navigation with Up/Down arrow keys.
/// - Command repeat with Up+Enter.
class InputBar extends ConsumerStatefulWidget {
  const InputBar({super.key});

  @override
  ConsumerState<InputBar> createState() => _InputBarState();
}

class _InputBarState extends ConsumerState<InputBar> {
  late final TextEditingController _controller =
      ref.read(inputControllerProvider);
  late final FocusNode _focusNode = ref.read(inputFocusProvider);

  // TAB completion state.
  String? _tabPrefix;
  int _tabInsertStart = 0;
  int _tabCycleIndex = -1;
  List<String> _tabMatches = [];

  @override
  void initState() {
    super.initState();
    _focusNode.addListener(_onFocusChange);
    // Start the asset probe now so `_send` sees a settled answer, not a
    // still-loading one that would send `#15 …` to the MUD verbatim.
    ref.read(localFeaturesAvailableProvider);
  }

  @override
  void dispose() {
    _focusNode.removeListener(_onFocusChange);
    // Both _controller and _focusNode are owned by Riverpod providers and
    // disposed via ref.onDispose — don't dispose them here.
    super.dispose();
  }

  /// Select all text when the input bar gains focus.
  void _onFocusChange() {
    // Clicking away from the open input in play mode closes it again.
    if (!_focusNode.hasFocus) {
      ref.read(playModeProvider.notifier).closeInput();
      return;
    }
    if (_focusNode.hasFocus && _controller.text.isNotEmpty) {
      Future.microtask(() {
        _controller.selection = TextSelection(
          baseOffset: 0,
          extentOffset: _controller.text.length,
        );
      });
    }
  }

  void _send() {
    final command = _controller.text;
    ref.read(userActivityTrackerProvider).markInteraction();

    // Quick alias creation: `#al <alias> <expansion>`. Handled entirely
    // client-side and intercepted *before* alias expansion so semicolons in
    // the expansion are stored verbatim rather than split into commands.
    final aliasCommand = AliasCommand.parse(command);
    if (aliasCommand != null) {
      _handleAliasCommand(aliasCommand, command);
      return;
    }

    final service = ref.read(connectionServiceProvider);
    final history = ref.read(commandHistoryProvider.notifier);
    final aliasEngine = ref.read(aliasEngineProvider);

    // Expand aliases — may produce multiple commands (semicolons). A
    // local-only `#15 buy beer;drink beer` expands its body once and repeats
    // the result.
    final local = ref.read(localFeaturesAvailableProvider).value == true;
    final repeat = local ? RepeatCommand.parse(command) : null;
    // Local-only speed walk: `21ne` sends 21 norths and an east, and the
    // walker hides the rooms on the way. Moves skip alias expansion.
    final walk = local && repeat == null ? SpeedWalkPath.parse(command) : null;
    if (walk != null) ref.read(speedWalkProvider.notifier).begin(walk);
    final expanded = walk != null
        ? walk.moves
        : repeat == null
            ? aliasEngine.expand(command)
            : repeat.repeat(aliasEngine.expand(repeat.body));
    final settings = ref.read(settingsProvider);
    // Break commands (e.g. `breakdo`) to drop into history after a loop
    // command like `dotimes` is sent. Collected as a set so a multi-command
    // line adds each break command only once.
    final breakCommands = <String>{};
    for (final cmd in expanded) {
      // Suppress emoji parsing for map output so ASCII art renders cleanly.
      if (cmd.trim().toLowerCase() == 'read map') {
        ref.read(terminalBufferProvider.notifier).suppressEmojiUntilPrompt();
      }
      final breakCmd = CommandLoops.breakCommandFor(cmd);
      if (breakCmd != null) breakCommands.add(breakCmd);
      final outgoing = settings.emojiParsingEnabled
          ? EmojiParser.reverseEmojis(cmd)
          : cmd;
      service.sendCommand(outgoing);
    }
    history.add(command);
    // After the sent command, add any loop-break commands so they become the
    // most-recent history entries — one Up-arrow recalls `breakdo`. Added to
    // history only; never sent automatically.
    for (final breakCmd in breakCommands) {
      history.add(breakCmd);
    }
    _resetHistorySearch();
    ref.read(gameStateProvider.notifier).recordDirectionalAttempt(command);
    // Select all text so the user can resend with Enter or type to replace.
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );

    // Play mode: sending closes the input again (the WoW chat loop). The
    // text stays, selected, so Enter Enter resends it.
    if (ref.read(playModeProvider) == PlayMode.input) {
      // Typed commands fill the action bar's free slots.
      autoAddTypedCommand(ref, command);
      ref.read(playModeProvider.notifier).closeInput();
      return;
    }

    // On mobile with keyboard-hiding enabled, dismiss the keyboard after
    // sending so the user can see more of the output. Otherwise keep focus.
    if (_shouldHideKeyboard(settings)) {
      _focusNode.unfocus();
      SystemChannels.textInput.invokeMethod('TextInput.hide');
    } else if (ref.read(playModeProvider) != PlayMode.play) {
      // In play mode with the input closed (a pick from Command History
      // via H), the play-mode keys keep focus.
      _focusNode.requestFocus();
    }
  }

  /// Creates (or updates) an alias from a parsed `#al` command and echoes
  /// local confirmation into the terminal. Never sends anything to the MUD.
  void _handleAliasCommand(AliasCommand cmd, String raw) {
    final buffer = ref.read(terminalBufferProvider.notifier);

    if (!cmd.isValid) {
      buffer.addLocalLine(cmd.error!, isError: true);
    } else {
      final keyword = cmd.keyword!;
      final expansion = cmd.expansion!;
      final notifier = ref.read(aliasRulesProvider.notifier);

      // Overwrite an existing alias with the same keyword rather than create
      // a duplicate (keeps the keyword unambiguous for the engine).
      AliasRule? existing;
      for (final rule in ref.read(aliasRulesProvider)) {
        if (rule.keyword == keyword) {
          existing = rule;
          break;
        }
      }

      if (existing != null) {
        notifier.updateRule(
          existing.copyWith(expansion: expansion, enabled: true),
        );
        buffer.addLocalLine('Alias updated: $keyword → $expansion');
      } else {
        notifier.addRule(AliasRule(
          id: 'alias_${DateTime.now().millisecondsSinceEpoch}',
          keyword: keyword,
          expansion: expansion,
        ));
        buffer.addLocalLine('Alias created: $keyword → $expansion');
      }
    }

    // Keep the raw `#al ...` line in history so it can be recalled/edited,
    // then reselect the input for a quick follow-up.
    ref.read(commandHistoryProvider.notifier).add(raw);
    _resetHistorySearch();
    _controller.selection = TextSelection(
      baseOffset: 0,
      extentOffset: _controller.text.length,
    );
    _focusNode.requestFocus();
  }

  /// Whether mobile keyboard-hiding is active for the current layout.
  bool _shouldHideKeyboard(AppSettings settings) {
    if (!settings.hideKeyboardOnMobile) return false;
    final width = MediaQuery.of(context).size.width;
    return width < 768;
  }

  /// The text in the input bar when the user first pressed Up.
  /// Used as the prefix filter for history navigation.
  String? _historySearchPrefix;

  void _historyUp() {
    final history = ref.read(commandHistoryProvider.notifier);
    // On the first Up press, capture the current input as the search prefix.
    _historySearchPrefix ??= _controller.text;
    final previous = history.previous(_historySearchPrefix!);
    if (previous != null) {
      _controller.text = previous;
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    }
  }

  void _historyDown() {
    final history = ref.read(commandHistoryProvider.notifier);
    final next = history.next();
    if (next != null) {
      _controller.text = next;
      _controller.selection = TextSelection.collapsed(
        offset: _controller.text.length,
      );
    }
  }

  void _resetHistorySearch() {
    _historySearchPrefix = null;
    ref.read(commandHistoryProvider.notifier).resetPosition();
  }

  void _resetTabCompletion() {
    _tabPrefix = null;
    _tabCycleIndex = -1;
    _tabMatches = [];
  }

  /// Accepts a mobile auto-completion suggestion: replaces the input with
  /// [completion] (trailing space preserved), parks the cursor at the end, and
  /// keeps focus so the user can keep typing — mirroring desktop TAB accept.
  void _applyCompletion(String completion) {
    _resetTabCompletion();
    _resetHistorySearch();
    _controller.text = completion;
    _controller.selection = TextSelection.collapsed(offset: completion.length);
    _focusNode.requestFocus();
  }

  void _handleTab() {
    final words = ref.read(recentWordsProvider);
    if (words.isEmpty) return;

    if (_tabPrefix == null) {
      // Start a new completion cycle.
      final text = _controller.text;
      final cursor = _controller.selection.baseOffset;
      if (cursor < 0) return;

      // Scan backwards from cursor to find word start.
      var wordStart = cursor;
      while (wordStart > 0 && text[wordStart - 1] != ' ') {
        wordStart--;
      }
      final prefix = text.substring(wordStart, cursor).toLowerCase();

      // Filter matches.
      _tabMatches = completionsFor(words, prefix);
      if (_tabMatches.isEmpty) return;

      _tabPrefix = prefix;
      _tabInsertStart = wordStart;
      _tabCycleIndex = 0;
    } else {
      // Cycle to next match.
      _tabCycleIndex = (_tabCycleIndex + 1) % _tabMatches.length;
    }

    final match = _tabMatches[_tabCycleIndex];
    final text = _controller.text;
    // Find end of current completed word (from insert start to next space or end).
    final afterInsert = text.substring(_tabInsertStart);
    final spaceIdx = afterInsert.indexOf(' ');
    final wordEnd = spaceIdx < 0
        ? text.length
        : _tabInsertStart + spaceIdx;

    final newText = text.substring(0, _tabInsertStart) +
        match +
        text.substring(wordEnd);
    _controller.text = newText;
    _controller.selection = TextSelection.collapsed(
      offset: _tabInsertStart + match.length,
    );
  }

  KeyEventResult _handleKey(FocusNode node, KeyEvent event) {
    if (event is! KeyDownEvent && event is! KeyRepeatEvent) {
      return KeyEventResult.ignored;
    }

    // Ctrl/Cmd+1/2/3 to switch social tabs.
    final ctrlOrCmd = HardwareKeyboard.instance.logicalKeysPressed.any((k) =>
        k == LogicalKeyboardKey.controlLeft ||
        k == LogicalKeyboardKey.controlRight ||
        k == LogicalKeyboardKey.metaLeft ||
        k == LogicalKeyboardKey.metaRight);
    if (ctrlOrCmd) {
      int? tabIndex;
      if (event.logicalKey == LogicalKeyboardKey.digit1) tabIndex = 0;
      if (event.logicalKey == LogicalKeyboardKey.digit2) tabIndex = 1;
      if (event.logicalKey == LogicalKeyboardKey.digit3) tabIndex = 2;
      if (tabIndex != null) {
        final panelState = ref.read(socialPanelProvider);
        if (panelState.tabMode == PanelTabMode.tabbed) {
          ref.read(socialPanelProvider.notifier).setActiveTab(tabIndex);
        }
        return KeyEventResult.handled;
      }
    }

    if (event.logicalKey == LogicalKeyboardKey.tab) {
      _handleTab();
      return KeyEventResult.handled;
    }

    // Any non-TAB key resets completion state.
    _resetTabCompletion();

    // Play mode: Enter or Esc on an empty input closes it without sending.
    final playInput = ref.read(playModeProvider) == PlayMode.input;
    if (playInput &&
        _controller.text.trim().isEmpty &&
        (event.logicalKey == LogicalKeyboardKey.escape ||
            event.logicalKey == LogicalKeyboardKey.enter)) {
      ref.read(playModeProvider.notifier).closeInput();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.escape) {
      _controller.clear();
      _resetHistorySearch();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowUp) {
      _historyUp();
      return KeyEventResult.handled;
    }
    if (event.logicalKey == LogicalKeyboardKey.arrowDown) {
      _historyDown();
      return KeyEventResult.handled;
    }

    if (event.logicalKey == LogicalKeyboardKey.enter) {
      _send();
      return KeyEventResult.handled;
    }

    // Any other key resets history search — user is typing new input.
    _resetHistorySearch();

    return KeyEventResult.ignored;
  }

  Widget _buildTextField(double fontSize, int wrapWidth, bool autofocus) {
    final mib = ref.watch(settingsProvider.select((s) => s.mobileInput));
    final textField = Focus(
      onKeyEvent: _handleKey,
      child: TextField(
        controller: _controller,
        focusNode: _focusNode,
        autofocus: autofocus,
        maxLines: 1,
        autocorrect: mib.autocorrect,
        enableSuggestions: mib.enableSuggestions,
        smartDashesType: mib.smartDashesType,
        smartQuotesType: mib.smartQuotesType,
        style: TextStyle(
          fontFamily: 'JetBrainsMono',
          fontSize: fontSize,
        ),
        decoration: const InputDecoration(
          hintText: 'Enter command...',
          border: InputBorder.none,
          isDense: true,
          contentPadding: EdgeInsets.symmetric(vertical: 8),
          filled: false,
        ),
        // Soft-keyboard input doesn't route through _onKeyEvent, so the
        // history walk has to be reset here instead. Programmatic
        // controller updates (e.g. _historyUp) don't fire onChanged, so
        // walking the chip back and forth stays consistent.
        onChanged: (_) {
          _resetHistorySearch();
          ref.read(userActivityTrackerProvider).markInteraction();
        },
        onSubmitted: (_) => _send(),
      ),
    );

    if (wrapWidth <= 0) return textField;

    // Constrain width so Flutter's word-wrap breaks lines at ~N characters.
    final charWidth = _measureCharWidth(fontSize);
    // Add small padding to avoid premature wrapping.
    final maxWidth = charWidth * wrapWidth + 8;

    return Align(
      alignment: Alignment.centerLeft,
      child: ConstrainedBox(
        constraints: BoxConstraints(maxWidth: maxWidth),
        child: textField,
      ),
    );
  }

  /// Measures the width of a single monospace character at the given font size.
  double _measureCharWidth(double fontSize) {
    final painter = TextPainter(
      text: TextSpan(
        text: 'X',
        style: TextStyle(fontFamily: 'JetBrainsMono', fontSize: fontSize),
      ),
      textDirection: TextDirection.ltr,
    )..layout();
    return painter.size.width;
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final settings = ref.watch(settingsProvider);
    final fontSize = settings.fontSize;
    final wrapWidth = settings.inputWrapWidth;
    final autofocus = !_shouldHideKeyboard(settings);
    final isMobile = MediaQuery.of(context).size.width < 768;

    // When the login dialog closes (character chosen, guest, or cancel),
    // move keyboard focus here — the input bar is where the user drives the
    // game from. Deferred one frame so the dialog is gone and its focus
    // released first. Skipped when mobile keyboard-hiding is on, so we don't
    // pop the soft keyboard against the user's preference.
    ref.listen(loginProvider, (prev, next) {
      if (prev is LoginPromptDetected && next is! LoginPromptDetected) {
        if (_shouldHideKeyboard(ref.read(settingsProvider))) return;
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (!mounted) return;
          if (ref.read(playModeProvider) == PlayMode.play && !isMobile) {
            ref.read(playModeFocusProvider).requestFocus();
          } else {
            _focusNode.requestFocus();
          }
        });
      }
    });

    // Play mode: the strip stands in for the closed input; Enter brings the
    // field back, focused. Leaving play mode focuses it too, so typing
    // carries on straight away.
    final playMode = isMobile ? PlayMode.off : ref.watch(playModeProvider);
    // H in play mode: open Command History, as the History button does.
    ref.listen<int>(commandHistoryRequestProvider, (_, _) {
      if (mounted) _showHistorySheet();
    });
    ref.listen<PlayMode>(playModeProvider, (prev, next) {
      final left = next == PlayMode.off && prev != null && prev.isOn;
      if (next != PlayMode.input && !left) return;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (mounted) _focusNode.requestFocus();
      });
    });
    if (playMode == PlayMode.play) return const PlayModeStrip();

    final inputBar = Container(
      padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 6),
      decoration: BoxDecoration(
        color: theme.colorScheme.surface,
        border: playMode == PlayMode.input
            ? Border.all(color: PlayModeStrip.green, width: 1.5)
            : Border(
                top: BorderSide(
                  color: theme.colorScheme.primary.withAlpha(60),
                ),
              ),
      ),
      child: Row(
        children: [
          // History button — opens a sheet with the last few commands plus
          // smart counterparts (enter↔leave, open/close ↔ opposite door).
          // Tap an entry to re-send instantly. Replaces the old up-arrow
          // chip on the right; keyboard ArrowUp still walks history for
          // desktop users.
          IconButton(
            icon: Icon(
              Icons.history,
              color: theme.colorScheme.primary.withAlpha(200),
            ),
            onPressed: _showHistorySheet,
            tooltip: 'Recent commands',
            visualDensity: VisualDensity.compact,
          ),

          // Command prompt indicator.
          Text(
            '>',
            style: TextStyle(
              fontFamily: 'JetBrainsMono',
              fontSize: fontSize + 2,
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
            ),
          ),
          const SizedBox(width: 8),

          // Text input field.
          Expanded(
            child: _buildTextField(fontSize, wrapWidth, autofocus),
          ),

          // Send button (mainly for mobile).
          IconButton(
            icon: Icon(
              Icons.send_rounded,
              color: theme.colorScheme.primary,
            ),
            onPressed: _send,
            tooltip: 'Send command',
            visualDensity: VisualDensity.compact,
          ),
        ],
      ),
    );

    // Desktop drives completion via the TAB key; mobile gets a tappable
    // suggestion bar above the input instead.
    if (!isMobile) return inputBar;
    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        _buildSuggestionBar(theme, fontSize),
        inputBar,
      ],
    );
  }

  /// Accepts a mobile Hint. Complete commands go straight to the MUD;
  /// partial templates (completions ending in a space, e.g. `dotimes 30 `)
  /// fill the input instead so the user can finish typing.
  void _applyHint(CompletionHint hint) {
    if (!hint.sendsOnTap) {
      _applyCompletion(hint.resolvedInput);
      return;
    }
    _resetTabCompletion();
    _resetHistorySearch();
    _controller.text = hint.resolvedInput;
    _send();
  }

  /// A horizontal bar of tappable Hints shown above the input on mobile —
  /// the tap-able port of desktop TAB completion. Offers rule completions
  /// (`po` → `powerup`) and recent-word prefix completions (`i t` → the
  /// words TAB would cycle). Renders nothing when there is no match, so it
  /// takes no space.
  Widget _buildSuggestionBar(ThemeData theme, double fontSize) {
    final rules = ref.watch(completionRulesProvider);
    final recentWords = ref.watch(recentWordsProvider);
    return ValueListenableBuilder<TextEditingValue>(
      valueListenable: _controller,
      builder: (context, value, _) {
        final hints = buildCompletionHints(
          rules: rules,
          recentWords: recentWords,
          input: value.text,
        );
        if (hints.isEmpty) return const SizedBox.shrink();
        return Padding(
          padding: const EdgeInsets.fromLTRB(8, 0, 8, 6),
          child: Align(
            alignment: Alignment.centerLeft,
            child: Wrap(
              spacing: 8,
              runSpacing: 4,
              children: [
                for (final hint in hints)
                  _CompletionChip(
                    label: hint.label,
                    fontSize: fontSize,
                    theme: theme,
                    // A send-on-tap hint gets the send glyph; a partial
                    // template keeps the "fills the input" tab glyph.
                    icon: hint.sendsOnTap
                        ? Icons.send_rounded
                        : Icons.keyboard_tab,
                    onTap: () => _applyHint(hint),
                  ),
              ],
            ),
          ),
        );
      },
    );
  }

  Future<void> _showHistorySheet() async {
    final chosen = await showRecentCommandsSheet(context, ref);
    if (chosen == null || !mounted) return;
    switch (chosen.intent) {
      case HistoryIntent.makeAlias:
        // Turn the picked command into a new alias, pre-filling its expansion.
        openAliasEditor(context, initialExpansion: chosen.command);
      case HistoryIntent.makeTrigger:
        openTextLinkRuleEditor(context,
            initialCommand: chosen.command, kind: RuleListKind.commandTrigger);
      case HistoryIntent.makeTextLink:
        openTextLinkRuleEditor(context, initialCommand: chosen.command);
      case HistoryIntent.send:
        _sendCommandFromHistory(chosen.command);
    }
  }

  /// Sends a command picked from the history sheet. Doesn't expand aliases
  /// further (the history already stores the user's typed input, which the
  /// regular send path will expand if appropriate via [_controller]).
  void _sendCommandFromHistory(String command) {
    _controller.text = command;
    _controller.selection = TextSelection.collapsed(
      offset: _controller.text.length,
    );
    _send();
  }
}

/// What the user picked in the Recent-commands sheet: re-send the command,
/// or open the alias / trigger / text-link editor pre-filled with it.
enum HistoryIntent { send, makeAlias, makeTrigger, makeTextLink }

class HistoryChoice {
  final String command;
  final HistoryIntent intent;
  const HistoryChoice(this.command, this.intent);
}

/// How many recent commands the sheet lists at a given width. Mobile lists
/// 16 and scrolls the overflow; desktop shows the full retained history
/// (`CommandHistoryService.maxEntries` = 20).
const int _recentSheetCountMobile = 16;
const int _recentSheetCountDesktop = 20;

/// Presents the Recent-commands sheet and resolves with the user's pick, or
/// null if they dismissed it (or there was nothing to show — in which case a
/// notification explains why).
///
/// Public so callers other than the input bar's History button can open it —
/// notably `AA_DEMO` screenshot builds, which need the sheet on screen
/// without a synthetic tap. Mirrors `openAliasEditor` /
/// `openTextLinkRuleEditor`.
Future<HistoryChoice?> showRecentCommandsSheet(
  BuildContext context,
  WidgetRef ref,
) async {
  final history = ref.read(commandHistoryProvider);
  final isMobile = MediaQuery.of(context).size.width < 768;
  final count = isMobile ? _recentSheetCountMobile : _recentSheetCountDesktop;
  final recent = history.take(count).toList();
  // Counterparts derived from the same recent commands. Dedup against
  // history so the user doesn't see "leave" twice when both legs are
  // already in history.
  final counterparts = <String>{};
  for (final cmd in recent) {
    counterparts.addAll(CommandCounterparts.counterpartsOf(cmd));
  }
  counterparts.removeAll(recent);

  if (recent.isEmpty && counterparts.isEmpty) {
    ref.read(appNotificationsProvider.notifier).show('No command history yet');
    return null;
  }

  // Local-only, like the terminal menu's "Create Trigger".
  final triggers = ref.read(localFeaturesAvailableProvider).value ?? false;

  return showModalBottomSheet<HistoryChoice>(
    context: context,
    showDragHandle: true,
    isScrollControlled: true,
    builder: (ctx) => _HistorySheet(
      recent: recent,
      counterparts: counterparts.toList(),
      triggersAvailable: triggers,
    ),
  );
}

/// Bottom-sheet body for the History button. Two sections: literal recent
/// commands (newest-first) and derived counterparts. Tapping a row's body
/// pops the sheet to send that command; tapping its "+" pops to make an alias.
/// Long-press or right-click a row for the full create-rule menu.
/// Scrollable so the longer desktop list can't overflow the sheet.
class _HistorySheet extends StatelessWidget {
  final List<String> recent;
  final List<String> counterparts;
  final bool triggersAvailable;

  const _HistorySheet({
    required this.recent,
    required this.counterparts,
    required this.triggersAvailable,
  });

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return SafeArea(
      // Cap the sheet at ~60% of the window so the longer desktop list scrolls
      // instead of pushing past the screen; shorter lists shrink-wrap.
      child: ConstrainedBox(
        constraints: BoxConstraints(
          maxHeight: MediaQuery.of(context).size.height * 0.6,
        ),
        child: ListView(
          shrinkWrap: true,
          padding: const EdgeInsets.only(bottom: 12),
          children: [
            // Counterparts lead: they're the short, situational follow-ups
            // (leave/out, close the door you just opened) the user reaches
            // for immediately, so they shouldn't be a scroll away below a
            // 16-entry history.
            if (counterparts.isNotEmpty) ...[
              _SectionLabel(
                icon: Icons.swap_horiz,
                label: 'Counterparts',
                theme: theme,
              ),
              for (final cmd in counterparts)
                _CommandRow(
                  command: cmd,
                  theme: theme,
                  isCounterpart: true,
                  triggersAvailable: triggersAvailable,
                ),
            ],
            if (recent.isNotEmpty) ...[
              if (counterparts.isNotEmpty) const Divider(height: 16),
              _SectionLabel(
                icon: Icons.history,
                label: 'Recent',
                theme: theme,
              ),
              for (final cmd in recent)
                _CommandRow(
                  command: cmd,
                  theme: theme,
                  triggersAvailable: triggersAvailable,
                ),
            ],
          ],
        ),
      ),
    );
  }
}

class _SectionLabel extends StatelessWidget {
  final IconData icon;
  final String label;
  final ThemeData theme;

  const _SectionLabel({
    required this.icon,
    required this.label,
    required this.theme,
  });

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 4, 20, 8),
      child: Row(
        children: [
          Icon(icon, size: 16, color: theme.colorScheme.primary),
          const SizedBox(width: 8),
          Text(
            label,
            style: theme.textTheme.labelLarge?.copyWith(
              color: theme.colorScheme.primary,
              fontWeight: FontWeight.bold,
              letterSpacing: 0.5,
            ),
          ),
        ],
      ),
    );
  }
}

class _CommandRow extends StatelessWidget {
  final String command;
  final ThemeData theme;

  /// Marks a derived "counterpart" row: shows a trailing ↳ hint and no alias
  /// button (only literal recent commands can be turned into aliases).
  final bool isCounterpart;

  /// Offer "Create trigger…" in the long-press menu (local builds only).
  final bool triggersAvailable;

  const _CommandRow({
    required this.command,
    required this.theme,
    this.isCounterpart = false,
    this.triggersAvailable = false,
  });

  /// Long-press / right-click menu: create a rule that sends [command].
  Future<void> _showCreateMenu(BuildContext context, Offset global) async {
    final navigator = Navigator.of(context);
    final overlay =
        Overlay.of(context).context.findRenderObject() as RenderBox;
    final pos = overlay.globalToLocal(global);
    final intent = await showMenu<HistoryIntent>(
      context: context,
      position: RelativeRect.fromLTRB(pos.dx, pos.dy, pos.dx, pos.dy),
      items: [
        if (!isCounterpart)
          const PopupMenuItem(
            value: HistoryIntent.makeAlias,
            child: Text('Create alias…'),
          ),
        if (triggersAvailable)
          const PopupMenuItem(
            value: HistoryIntent.makeTrigger,
            child: Text('Create trigger…'),
          ),
        const PopupMenuItem(
          value: HistoryIntent.makeTextLink,
          child: Text('Create text link rule…'),
        ),
      ],
    );
    if (intent != null) navigator.pop(HistoryChoice(command, intent));
  }

  @override
  Widget build(BuildContext context) {
    // Counterparts just mark themselves with a ↳; recent commands get a "+"
    // that opens the alias editor pre-filled with the command as the expansion.
    final Widget trailing = isCounterpart
        ? Icon(
            Icons.subdirectory_arrow_right,
            size: 18,
            color: theme.colorScheme.onSurface.withAlpha(120),
          )
        : IconButton(
            icon: const Icon(Icons.add, size: 20),
            color: theme.colorScheme.primary,
            tooltip: 'Create alias from this command',
            visualDensity: VisualDensity.compact,
            onPressed: () => Navigator.of(context)
                .pop(HistoryChoice(command, HistoryIntent.makeAlias)),
          );

    Offset pressAt = Offset.zero;
    return InkWell(
      onTap: () => Navigator.of(context)
          .pop(HistoryChoice(command, HistoryIntent.send)),
      onTapDown: (d) => pressAt = d.globalPosition,
      onLongPress: () => _showCreateMenu(context, pressAt),
      onSecondaryTapUp: (d) => _showCreateMenu(context, d.globalPosition),
      child: Padding(
        // Recent rows get their height from the "+" IconButton; counterpart
        // rows have only a plain icon, so pad them to a comparable height.
        padding: EdgeInsets.symmetric(
          horizontal: 20,
          vertical: isCounterpart ? 12 : 4,
        ),
        child: Row(
          children: [
            Expanded(
              child: Text(
                command,
                style: const TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: 14,
                ),
              ),
            ),
            trailing,
          ],
        ),
      ),
    );
  }
}

/// A tappable pill in the mobile auto-completion bar. Shows the completion
/// text (trailing space trimmed for display) behind a small accept icon;
/// tapping fills the full completion into the input.
class _CompletionChip extends StatelessWidget {
  final String label;
  final double fontSize;
  final ThemeData theme;
  final IconData icon;
  final VoidCallback onTap;

  const _CompletionChip({
    required this.label,
    required this.fontSize,
    required this.theme,
    required this.onTap,
    this.icon = Icons.keyboard_tab,
  });

  @override
  Widget build(BuildContext context) {
    return Material(
      color: theme.colorScheme.primary.withAlpha(30),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 6),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              Icon(
                icon,
                size: 14,
                color: theme.colorScheme.primary,
              ),
              const SizedBox(width: 6),
              Text(
                label.trimRight(),
                style: TextStyle(
                  fontFamily: 'JetBrainsMono',
                  fontSize: fontSize - 1,
                  color: theme.colorScheme.primary,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

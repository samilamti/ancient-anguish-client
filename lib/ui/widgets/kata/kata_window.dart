import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/social_panel_state.dart';
import '../../../providers/kata_provider.dart';
import '../../../providers/local_features_provider.dart';
import '../../../providers/settings_provider.dart';
import '../../../providers/social_panel_provider.dart';
import '../../../services/kata/kata_engine.dart';
import '../social/panel_title_bar.dart';

/// Below this width the Social Windows pane is a fullscreen overlay, so the
/// Katas can't be docked into it and always float.
const _mobileWidth = 768.0;

/// Whether the Social Windows pane can hold the Katas tab on this screen.
bool _paneCanDock(BuildContext context, WidgetRef ref) =>
    ref.watch(socialWindowsEnabledProvider) &&
    MediaQuery.of(context).size.width >= _mobileWidth;

/// The floating Katas window, styled like the Social Windows: an on/off
/// switch and the Start of Battle, Battle and End of Battle slots. The slot
/// firing right now is highlighted. When docked it lives as a tab of the
/// Social Windows pane instead, and this overlay stays empty unless that
/// pane isn't showing.
class KataWindowOverlay extends ConsumerWidget {
  const KataWindowOverlay({super.key});

  static const width = 300.0;
  static const maxHeight = 560.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final available = ref.watch(localFeaturesAvailableProvider).value ?? false;
    final window = ref.watch(kataWindowProvider);
    if (!available || !window.open) return const SizedBox.shrink();

    final docked = ref.watch(settingsProvider.select((s) => s.kataDocked));
    final canDock = _paneCanDock(context, ref);
    if (docked && canDock && _paneShowsKatas(ref.watch(socialPanelProvider))) {
      return const SizedBox.shrink();
    }

    final size = MediaQuery.of(context).size;
    final w = width.clamp(200.0, size.width - 16).toDouble();
    // Keep the title bar reachable however far it was dragged.
    final left = window.position.dx.clamp(0.0, size.width - w).toDouble();
    final top = window.position.dy.clamp(0.0, size.height - 40).toDouble();
    final notifier = ref.read(kataWindowProvider.notifier);

    return Stack(children: [
      Positioned(
        left: left,
        top: top,
        width: w,
        child: ConstrainedBox(
          constraints: BoxConstraints(
            maxHeight: maxHeight.clamp(120.0, size.height - top).toDouble(),
          ),
          child: Material(
            elevation: 8,
            color: Theme.of(context).colorScheme.surface,
            borderRadius: BorderRadius.circular(8),
            clipBehavior: Clip.antiAlias,
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                PanelTitleBar(
                  title: 'Katas',
                  isDocked: docked,
                  isTabbed: false,
                  onClose: notifier.close,
                  onDock: canDock ? notifier.dock : null,
                  dockTooltip: 'Dock into Social Windows',
                  onUndock: notifier.undock,
                  onPanStart: (_) {},
                  onPanUpdate: (d) => notifier.moveBy(d.delta),
                  onPanEnd: (_) {},
                ),
                const Flexible(child: KataPanelBody()),
              ],
            ),
          ),
        ),
      ),
    ]);
  }

  /// The combined pane is on screen, so its Katas tab is reachable.
  static bool _paneShowsKatas(SocialWindowsState s) =>
      s.tabMode == PanelTabMode.tabbed &&
      s.chatPanel.visible &&
      s.tellsPanel.visible &&
      s.partyPanel.visible &&
      s.notesPanel.visible;
}

/// The Katas' switch and slots, shared by the floating window and the Katas
/// tab of the Social Windows pane. [onPopOut] adds a button that takes the
/// Katas back out of the pane.
class KataPanelBody extends ConsumerWidget {
  const KataPanelBody({super.key, this.onPopOut});

  final VoidCallback? onPopOut;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final kata = ref.watch(kataProvider);
    final settings = ref.watch(settingsProvider);

    final step = kata.slot > 0 ? ' · second ${kata.slot}' : '';
    final String subtitle = switch (kata.section) {
      KataSection.start => 'Start of battle$step',
      KataSection.battle => 'In battle$step',
      KataSection.end => 'End of battle$step',
      null when kata.armed => 'Waiting for a fight',
      null => 'Runs in every fight once on',
    };

    return ListView(
      shrinkWrap: true,
      padding: const EdgeInsets.only(bottom: 8),
      children: [
        SwitchListTile(
          dense: true,
          secondary: Icon(Icons.sports_martial_arts,
              color: kata.armed ? Colors.green : null),
          title: Text(kata.armed ? 'On' : 'Off'),
          subtitle: Text(subtitle),
          value: kata.armed,
          onChanged: (_) => ref.read(kataProvider.notifier).toggle(),
        ),
        if (onPopOut != null)
          Align(
            alignment: Alignment.centerRight,
            child: Padding(
              padding: const EdgeInsets.only(right: 8),
              child: TextButton.icon(
                onPressed: onPopOut,
                icon: const Icon(Icons.open_in_new, size: 16),
                label: const Text('Pop out'),
              ),
            ),
          ),
        for (final section in KataSection.values)
          ..._section(theme, kata, section, settings.kataSection(section)),
        Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 0),
          child: Text(
            'One action a second. Start of battle runs once from the first '
            'blow, Battle loops until the fight ends, then End of battle runs '
            'once. Empty slots wait a second; empty slots after the last '
            'action in a section are skipped.',
            style: TextStyle(
                fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(150)),
          ),
        ),
      ],
    );
  }

  List<Widget> _section(ThemeData theme, KataState kata, KataSection section,
      List<String> slots) {
    final (String title, String hint) = switch (section) {
      KataSection.start => ('Start of battle', 'once, from the first blow'),
      KataSection.battle => ('Battle', 'loops until the fight ends'),
      KataSection.end => ('End of battle', 'once, after the fight'),
    };
    final active = kata.section == section;
    return [
      Padding(
        padding: const EdgeInsets.fromLTRB(16, 10, 16, 2),
        child: Text.rich(TextSpan(children: [
          TextSpan(
            text: title,
            style: theme.textTheme.titleSmall?.copyWith(
              fontWeight: FontWeight.bold,
              color: active ? Colors.green : null,
            ),
          ),
          TextSpan(
            text: '  $hint',
            style: TextStyle(
                fontSize: 12, color: theme.colorScheme.onSurface.withAlpha(150)),
          ),
        ])),
      ),
      for (var i = 0; i < slots.length; i++)
        _KataSlotField(
          section: section,
          index: i,
          value: slots[i],
          firing: active && kata.slot == i + 1,
        ),
    ];
  }
}

/// One numbered slot. Saves as you type.
class _KataSlotField extends ConsumerStatefulWidget {
  const _KataSlotField({
    required this.section,
    required this.index,
    required this.value,
    required this.firing,
  });

  final KataSection section;
  final int index;
  final String value;
  final bool firing;

  @override
  ConsumerState<_KataSlotField> createState() => _KataSlotFieldState();
}

class _KataSlotFieldState extends ConsumerState<_KataSlotField> {
  late final _controller = TextEditingController(text: widget.value);

  @override
  void didUpdateWidget(covariant _KataSlotField oldWidget) {
    super.didUpdateWidget(oldWidget);
    // Only adopt an outside change; never fight the player's own typing.
    if (widget.value != _controller.text.trim()) {
      _controller.text = widget.value;
    }
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    final n = widget.index + 1;
    return Container(
      color: widget.firing ? Colors.green.withAlpha(50) : null,
      padding: const EdgeInsets.fromLTRB(16, 2, 16, 2),
      child: Row(children: [
        SizedBox(
          width: 32,
          child: Text('${n}s',
              style: theme.textTheme.bodyMedium?.copyWith(
                fontWeight: widget.firing ? FontWeight.bold : null,
                color: widget.firing ? Colors.green : null,
              )),
        ),
        Expanded(
          child: TextField(
            key: ValueKey('kata-${widget.section.name}-$n'),
            controller: _controller,
            autocorrect: false,
            enableSuggestions: false,
            textInputAction: TextInputAction.next,
            decoration: const InputDecoration(
              isDense: true,
              hintText: 'nothing',
            ),
            onChanged: (v) => ref
                .read(settingsProvider.notifier)
                .setKataSlot(widget.index, v, section: widget.section),
          ),
        ),
      ]),
    );
  }
}

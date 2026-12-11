import 'package:flutter/widgets.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../../models/social_panel_state.dart';
import '../../../providers/social_panel_provider.dart';

/// Helpers for tool windows (Katas, Auto Hunt) that can dock into the
/// Social Windows pane as a tab.
///
/// Below [mobileWidth] that pane is a fullscreen overlay, so docking is not
/// offered and a docked window keeps floating. A docked window also floats
/// while the combined pane isn't on screen, so it is never unreachable.
abstract final class DockedTab {
  static const mobileWidth = 768.0;

  /// Whether the Social Windows pane can hold a docked tab on this screen.
  static bool paneCanDock(BuildContext context, WidgetRef ref) =>
      ref.watch(socialWindowsEnabledProvider) &&
      MediaQuery.of(context).size.width >= mobileWidth;

  /// Whether a docked window should hide its floating copy: the combined
  /// pane is on screen, so its tab is reachable.
  static bool showsInPane(BuildContext context, WidgetRef ref) {
    if (!paneCanDock(context, ref)) return false;
    final s = ref.watch(socialPanelProvider);
    return s.tabMode == PanelTabMode.tabbed &&
        s.chatPanel.visible &&
        s.tellsPanel.visible &&
        s.partyPanel.visible &&
        s.notesPanel.visible;
  }
}

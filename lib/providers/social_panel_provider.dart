import 'package:flutter/foundation.dart'
    show defaultTargetPlatform, kIsWeb, TargetPlatform;
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../models/social_panel_state.dart';
import 'settings_provider.dart';

/// Whether the current platform is desktop (not web).
bool isDesktopPlatform() {
  if (kIsWeb) return false;
  return defaultTargetPlatform == TargetPlatform.windows ||
      defaultTargetPlatform == TargetPlatform.macOS ||
      defaultTargetPlatform == TargetPlatform.linux;
}

/// Whether social windows are enabled (settings toggle only; the width-based
/// `!isMobile` guard in [HomeScreen] already prevents them on small screens).
final socialWindowsEnabledProvider = Provider<bool>((ref) {
  final settings = ref.watch(settingsProvider);
  return settings.socialWindowsEnabled;
});

/// Panel layout state.
final socialPanelProvider =
    NotifierProvider<SocialPanelNotifier, SocialWindowsState>(
        SocialPanelNotifier.new);

/// Manages panel visibility, position, docking, and tab mode.
class SocialPanelNotifier extends Notifier<SocialWindowsState> {
  @override
  SocialWindowsState build() => const SocialWindowsState();

  /// Screenshot/demo hook: hides every social panel so a capture shows the
  /// terminal rather than an empty "No chat messages yet" pane. Panel
  /// visibility persists per device, so a simulator with an old install
  /// otherwise opens with whatever was left on screen months ago.
  void hideAllForDemo() {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(visible: false),
      tellsPanel: state.tellsPanel.copyWith(visible: false),
      partyPanel: state.partyPanel.copyWith(visible: false),
      notesPanel: state.notesPanel.copyWith(visible: false),
    );
  }

  // ── Visibility ──

  void toggleChatVisible() {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(visible: !state.chatPanel.visible),
    );
  }

  void toggleTellsVisible() {
    state = state.copyWith(
      tellsPanel:
          state.tellsPanel.copyWith(visible: !state.tellsPanel.visible),
    );
  }

  void togglePartyVisible() {
    state = state.copyWith(
      partyPanel:
          state.partyPanel.copyWith(visible: !state.partyPanel.visible),
    );
  }

  void showChat() {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(visible: true),
    );
  }

  void showTells() {
    state = state.copyWith(
      tellsPanel: state.tellsPanel.copyWith(visible: true),
    );
  }

  void showParty() {
    state = state.copyWith(
      partyPanel: state.partyPanel.copyWith(visible: true),
    );
  }

  void toggleNotesVisible() {
    state = state.copyWith(
      notesPanel:
          state.notesPanel.copyWith(visible: !state.notesPanel.visible),
    );
  }

  void showNotes() {
    state = state.copyWith(
      notesPanel: state.notesPanel.copyWith(visible: true),
    );
  }

  /// Reopens every panel. The Communications button uses this when the
  /// windows are on but each one was closed with its X.
  void showAll() {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(visible: true),
      tellsPanel: state.tellsPanel.copyWith(visible: true),
      partyPanel: state.partyPanel.copyWith(visible: true),
      notesPanel: state.notesPanel.copyWith(visible: true),
    );
  }

  // ── Floating position ──

  void updateChatPosition(double x, double y) {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(x: x, y: y),
    );
  }

  void updateTellsPosition(double x, double y) {
    state = state.copyWith(
      tellsPanel: state.tellsPanel.copyWith(x: x, y: y),
    );
  }

  void updatePartyPosition(double x, double y) {
    state = state.copyWith(
      partyPanel: state.partyPanel.copyWith(x: x, y: y),
    );
  }

  void updateChatSize(double width, double height) {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(width: width, height: height),
    );
  }

  void updateTellsSize(double width, double height) {
    state = state.copyWith(
      tellsPanel: state.tellsPanel.copyWith(width: width, height: height),
    );
  }

  void updatePartySize(double width, double height) {
    state = state.copyWith(
      partyPanel: state.partyPanel.copyWith(width: width, height: height),
    );
  }

  void updateNotesPosition(double x, double y) {
    state = state.copyWith(
      notesPanel: state.notesPanel.copyWith(x: x, y: y),
    );
  }

  void updateNotesSize(double width, double height) {
    state = state.copyWith(
      notesPanel: state.notesPanel.copyWith(width: width, height: height),
    );
  }

  // ── Docking ──

  void dockChat(DockSide side) {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(dockSide: () => side),
    );
  }

  void undockChat() {
    state = state.copyWith(
      chatPanel: state.chatPanel.copyWith(dockSide: () => null),
    );
  }

  void dockTells(DockSide side) {
    state = state.copyWith(
      tellsPanel: state.tellsPanel.copyWith(dockSide: () => side),
    );
  }

  void undockTells() {
    state = state.copyWith(
      tellsPanel: state.tellsPanel.copyWith(dockSide: () => null),
    );
  }

  void dockParty(DockSide side) {
    state = state.copyWith(
      partyPanel: state.partyPanel.copyWith(dockSide: () => side),
    );
  }

  void undockParty() {
    state = state.copyWith(
      partyPanel: state.partyPanel.copyWith(dockSide: () => null),
    );
  }

  void dockNotes(DockSide side) {
    state = state.copyWith(
      notesPanel: state.notesPanel.copyWith(dockSide: () => side),
    );
  }

  void undockNotes() {
    state = state.copyWith(
      notesPanel: state.notesPanel.copyWith(dockSide: () => null),
    );
  }

  // ── Tab mode ──

  void combineIntoTabs() {
    state = state.copyWith(
      tabMode: PanelTabMode.tabbed,
      chatPanel: state.chatPanel.copyWith(visible: true),
      tellsPanel: state.tellsPanel.copyWith(visible: true),
      partyPanel: state.partyPanel.copyWith(visible: true),
      notesPanel: state.notesPanel.copyWith(visible: true),
    );
  }

  /// Shows the combined pane with [index] selected, e.g. the Katas tab.
  void showTab(int index) {
    combineIntoTabs();
    setActiveTab(index);
  }

  void separateFromTabs() {
    state = state.copyWith(tabMode: PanelTabMode.separate);
  }

  void setActiveTab(int index) {
    state = state.copyWith(
      activeTab: index,
      chatHasUnread: index == 0 ? false : state.chatHasUnread,
      tellsHasUnread: index == 1 ? false : state.tellsHasUnread,
      partyHasUnread: index == 2 ? false : state.partyHasUnread,
      achievementsHasUnread:
          index == 4 ? false : state.achievementsHasUnread,
    );
  }

  // ── Mobile open/close ──
  //
  // The SWC overlay on mobile covers the terminal fullscreen, so it needs
  // an explicit open/close gate. [openMobileTab] forces tabbed mode + all
  // panels visible (so the tabbed view renders) and activates the chosen
  // tab. [closeMobile] flips the ephemeral `mobileOpen` flag back off
  // without touching the per-panel visibility flags that desktop relies on.

  void openMobileTab(int index) {
    state = state.copyWith(
      mobileOpen: true,
      tabMode: PanelTabMode.tabbed,
      chatPanel: state.chatPanel.copyWith(visible: true),
      tellsPanel: state.tellsPanel.copyWith(visible: true),
      partyPanel: state.partyPanel.copyWith(visible: true),
      notesPanel: state.notesPanel.copyWith(visible: true),
      activeTab: index,
      chatHasUnread: index == 0 ? false : state.chatHasUnread,
      tellsHasUnread: index == 1 ? false : state.tellsHasUnread,
      partyHasUnread: index == 2 ? false : state.partyHasUnread,
      achievementsHasUnread:
          index == 4 ? false : state.achievementsHasUnread,
    );
  }

  void closeMobile() {
    state = state.copyWith(mobileOpen: false);
  }

  // ── Unread indicators ──

  void markChatUnread() {
    if (!state.chatHasUnread) {
      state = state.copyWith(chatHasUnread: true);
    }
  }

  void markTellsUnread() {
    if (!state.tellsHasUnread) {
      state = state.copyWith(tellsHasUnread: true);
    }
  }

  void markPartyUnread() {
    if (!state.partyHasUnread) {
      state = state.copyWith(partyHasUnread: true);
    }
  }

  void markAchievementsUnread() {
    if (!state.achievementsHasUnread) {
      state = state.copyWith(achievementsHasUnread: true);
    }
  }

  void clearChatUnread() {
    if (state.chatHasUnread) {
      state = state.copyWith(chatHasUnread: false);
    }
  }

  void clearTellsUnread() {
    if (state.tellsHasUnread) {
      state = state.copyWith(tellsHasUnread: false);
    }
  }

  void clearPartyUnread() {
    if (state.partyHasUnread) {
      state = state.copyWith(partyHasUnread: false);
    }
  }

  // ── Reset ──

  void reset() => state = const SocialWindowsState();
}

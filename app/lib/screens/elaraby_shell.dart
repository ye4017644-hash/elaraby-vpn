import 'package:material_ui/material_ui.dart';

import '../core/app_info.dart';
import '../core/elaraby_app_controller.dart';
import '../l10n/app_localizations.dart';
import '../widgets/elaraby_logo.dart';
import '../widgets/ltr_text.dart';
import 'home_screen.dart';
import 'profiles_screen.dart';
import 'settings_screen.dart';

/// Top-level 3-tab navigation shell hosting [HomeScreen], [ProfilesScreen],
/// and [SettingsScreen].
class ElarabyShell extends StatefulWidget {
  const ElarabyShell({
    super.key,
    required this.controller,
    this.initialIndex = 0,
    this.readClipboard,
  });

  static const int homeTabIndex = 0;
  static const int profilesTabIndex = 1;
  static const int settingsTabIndex = 2;

  /// Width threshold (Material 3 Expanded) at which navigation switches from
  /// a bottom [NavigationBar] to a side [NavigationRail].
  static const double wideNavigationBreakpoint = 840;

  /// Width threshold at which the desktop [NavigationRail] expands into a
  /// branded sidebar with full labels, logo header, and version footer.
  static const double extendedRailBreakpoint = 920;

  static const Key navigationBarKey = Key('shell_navigation_bar');
  static const Key navigationRailKey = Key('shell_navigation_rail');
  static const Key homeNavDestinationKey = Key('shell_nav_home');
  static const Key profilesNavDestinationKey = Key('shell_nav_profiles');
  static const Key settingsNavDestinationKey = Key('shell_nav_settings');

  final ElarabyAppController controller;
  final int initialIndex;
  final Future<String?> Function()? readClipboard;

  @override
  State<ElarabyShell> createState() => _ElarabyShellState();
}

class _ElarabyShellState extends State<ElarabyShell> {
  late int _selectedIndex;

  @override
  void initState() {
    super.initState();
    _selectedIndex = widget.initialIndex.clamp(
      ElarabyShell.homeTabIndex,
      ElarabyShell.settingsTabIndex,
    );
  }

  void _selectTab(int index) {
    if (index == _selectedIndex) return;
    setState(() {
      _selectedIndex = index;
    });
  }

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final theme = Theme.of(context);
    final viewportWidth = MediaQuery.sizeOf(context).width;
    final useRail = viewportWidth >= ElarabyShell.wideNavigationBreakpoint;
    final useExtendedRail =
        viewportWidth >= ElarabyShell.extendedRailBreakpoint;

    final bodyStack = IndexedStack(
      index: _selectedIndex,
      children: <Widget>[
        HomeScreen(
          controller: widget.controller,
          onOpenProfiles: () => _selectTab(ElarabyShell.profilesTabIndex),
          readClipboard: widget.readClipboard,
        ),
        ProfilesScreen(
          controller: widget.controller,
          readClipboard: widget.readClipboard,
        ),
        SettingsScreen(controller: widget.controller),
      ],
    );

    if (useRail) {
      return Scaffold(
        body: Row(
          children: <Widget>[
            NavigationRail(
              key: ElarabyShell.navigationRailKey,
              selectedIndex: _selectedIndex,
              onDestinationSelected: _selectTab,
              extended: useExtendedRail,
              minExtendedWidth: 204,
              labelType: useExtendedRail
                  ? NavigationRailLabelType.none
                  : NavigationRailLabelType.all,
              leading: Padding(
                padding: EdgeInsets.fromLTRB(
                  useExtendedRail ? 16 : 8,
                  18,
                  useExtendedRail ? 16 : 8,
                  20,
                ),
                child: useExtendedRail
                    ? Row(
                        mainAxisSize: MainAxisSize.min,
                        children: <Widget>[
                          const ElarabyLogo(size: 30, showGlow: true),
                          const SizedBox(width: 10),
                          Text(
                            l10n.appTitle,
                            style: theme.textTheme.titleMedium?.copyWith(
                              fontWeight: FontWeight.w700,
                              letterSpacing: 0.4,
                            ),
                          ),
                        ],
                      )
                    : const ElarabyLogo(size: 28, showGlow: true),
              ),
              trailing: Expanded(
                child: Align(
                  alignment: Alignment.bottomCenter,
                  child: Padding(
                    padding: const EdgeInsets.only(bottom: 16),
                    child: LtrText(
                      'v${AppInfo.version}',
                      style: theme.textTheme.labelSmall?.copyWith(
                        color: theme.colorScheme.onSurfaceVariant.withAlpha(
                          170,
                        ),
                      ),
                    ),
                  ),
                ),
              ),
              destinations: <NavigationRailDestination>[
                NavigationRailDestination(
                  icon: const Icon(Icons.shield_outlined),
                  selectedIcon: const Icon(Icons.shield),
                  label: Text(l10n.navHome),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.dns_outlined),
                  selectedIcon: const Icon(Icons.dns),
                  label: Text(l10n.navProfiles),
                ),
                NavigationRailDestination(
                  icon: const Icon(Icons.settings_outlined),
                  selectedIcon: const Icon(Icons.settings),
                  label: Text(l10n.navSettings),
                ),
              ],
            ),
            const VerticalDivider(thickness: 1, width: 1),
            Expanded(child: bodyStack),
          ],
        ),
      );
    }

    return Scaffold(
      body: bodyStack,
      bottomNavigationBar: NavigationBar(
        key: ElarabyShell.navigationBarKey,
        selectedIndex: _selectedIndex,
        onDestinationSelected: _selectTab,
        destinations: <NavigationDestination>[
          NavigationDestination(
            key: ElarabyShell.homeNavDestinationKey,
            icon: const Icon(Icons.shield_outlined),
            selectedIcon: const Icon(Icons.shield),
            label: l10n.navHome,
          ),
          NavigationDestination(
            key: ElarabyShell.profilesNavDestinationKey,
            icon: const Icon(Icons.dns_outlined),
            selectedIcon: const Icon(Icons.dns),
            label: l10n.navProfiles,
          ),
          NavigationDestination(
            key: ElarabyShell.settingsNavDestinationKey,
            icon: const Icon(Icons.settings_outlined),
            selectedIcon: const Icon(Icons.settings),
            label: l10n.navSettings,
          ),
        ],
      ),
    );
  }
}

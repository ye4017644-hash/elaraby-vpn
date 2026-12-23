import 'package:material_ui/material_ui.dart';

import '../core/elaraby_app_controller.dart';
import '../l10n/app_localizations.dart';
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

  static const Key navigationBarKey = Key('shell_navigation_bar');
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

    return Scaffold(
      body: IndexedStack(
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
      ),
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

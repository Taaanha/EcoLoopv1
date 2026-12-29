import 'package:material_ui/material_ui.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../services/ecoloop_repository.dart';
import 'analytics_screen.dart';
import 'climate_screen.dart';
import 'community_screen.dart';
import 'dashboard_screen.dart';
import 'profile_screen.dart';
import 'waste_screen.dart';

class AppShell extends StatefulWidget {
  const AppShell({super.key, required this.repository, required this.demoMode});
  final EcoLoopRepository repository;
  final bool demoMode;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;
  int _revision = 0;
  static const _destinations = [
    NavigationDestination(
      icon: Icon(Icons.space_dashboard_outlined),
      selectedIcon: Icon(Icons.space_dashboard),
      label: 'Home',
    ),
    NavigationDestination(
      icon: Icon(Icons.compost_outlined),
      selectedIcon: Icon(Icons.compost),
      label: 'Waste',
    ),
    NavigationDestination(
      icon: Icon(Icons.insights_outlined),
      selectedIcon: Icon(Icons.insights),
      label: 'Analytics',
    ),
    NavigationDestination(
      icon: Icon(Icons.hub_outlined),
      selectedIcon: Icon(Icons.hub),
      label: 'Twin',
    ),
    NavigationDestination(
      icon: Icon(Icons.groups_outlined),
      selectedIcon: Icon(Icons.groups),
      label: 'Community',
    ),
    NavigationDestination(
      icon: Icon(Icons.person_outline),
      selectedIcon: Icon(Icons.person),
      label: 'Profile',
    ),
  ];

  void _refresh() => setState(() => _revision++);

  Widget _page() => switch (_index) {
    0 => DashboardScreen(
      key: ValueKey('dashboard-$_revision'),
      repository: widget.repository,
      onAddWaste: () => setState(() => _index = 1),
      onOpenTwin: () => setState(() => _index = 3),
    ),
    1 => WasteScreen(
      key: ValueKey('waste-$_revision'),
      repository: widget.repository,
      onSaved: _refresh,
    ),
    2 => AnalyticsScreen(
      key: ValueKey('analytics-$_revision'),
      repository: widget.repository,
    ),
    3 => ClimateScreen(
      key: ValueKey('climate-$_revision'),
      repository: widget.repository,
    ),
    4 => CommunityScreen(
      key: ValueKey('community-$_revision'),
      repository: widget.repository,
      onChanged: _refresh,
    ),
    _ => ProfileScreen(
      key: ValueKey('profile-$_revision'),
      repository: widget.repository,
    ),
  };

  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 760;
    final user = widget.repository.supabase?.auth.currentUser;
    return Scaffold(
      appBar: AppBar(
        title: const Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.eco, color: Color(0xff477456)),
            SizedBox(width: 8),
            Text(
              'EcoLoop',
              style: TextStyle(fontWeight: FontWeight.w800, letterSpacing: -.4),
            ),
          ],
        ),
        actions: [
          Padding(
            padding: const EdgeInsets.symmetric(vertical: 13),
            child: Chip(
              visualDensity: VisualDensity.compact,
              avatar: Icon(
                widget.demoMode
                    ? Icons.science_outlined
                    : Icons.verified_user_outlined,
                size: 15,
                color: const Color(0xff467455),
              ),
              label: Text(
                widget.demoMode ? 'DEMO' : 'PRIVATE',
                style: const TextStyle(
                  fontSize: 9,
                  letterSpacing: .7,
                  fontWeight: FontWeight.w700,
                ),
              ),
              backgroundColor: const Color(0xffedf3eb),
              side: BorderSide.none,
            ),
          ),
          if (user != null)
            IconButton(
              tooltip: 'Sign out',
              onPressed: () => Supabase.instance.client.auth.signOut(),
              icon: const Icon(Icons.logout_outlined),
            ),
          const SizedBox(width: 8),
        ],
      ),
      body: wide
          ? Row(
              children: [
                NavigationRail(
                  selectedIndex: _index,
                  onDestinationSelected: (i) => setState(() => _index = i),
                  labelType: NavigationRailLabelType.all,
                  destinations: _destinations
                      .map(
                        (d) => NavigationRailDestination(
                          icon: d.icon,
                          selectedIcon: d.selectedIcon,
                          label: Text(d.label),
                        ),
                      )
                      .toList(),
                ),
                const VerticalDivider(width: 1),
                Expanded(child: _page()),
              ],
            )
          : _page(),
      bottomNavigationBar: wide
          ? null
          : NavigationBar(
              selectedIndex: _index,
              onDestinationSelected: (i) => setState(() => _index = i),
              destinations: _destinations,
              height: 68,
            ),
    );
  }
}

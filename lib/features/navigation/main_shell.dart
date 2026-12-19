import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/localization/app_localizations.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/carbon_calculation.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/models/seed_species.dart';
import '../admin/super_admin_dashboard_screen.dart';
import '../auth/sign_out_confirmation.dart';
import '../calculator/calculator_screen.dart';
import '../dashboard/society_dashboard_screen.dart';
import '../emissions/emissions_and_projects_screen.dart';
import '../home/home_screen.dart';
import '../marketplace/marketplace_screen.dart';
import '../notifications/notifications_screen.dart';
import '../pool/pool_dashboard_screen.dart';
import '../providers/app_providers.dart';
import '../settings/settings_screen.dart';
import '../workflows/areas_and_requests_screen.dart';
import '../workflows/campaigns_screen.dart';

class _NavDestinationItem {
  const _NavDestinationItem({
    required this.id,
    required this.label,
    required this.icon,
    required this.selectedIcon,
    required this.page,
    this.badgeCount = 0,
  });

  final String id;
  final String label;
  final IconData icon;
  final IconData selectedIcon;
  final Widget page;
  final int badgeCount;

  String get compactLabel => switch (id) {
    'primary' => switch (label) {
      'Platform Console' => 'Admin',
      'Pool Overview' => 'Pool',
      'Field Verification' => 'Verify',
      'Group / Estate' => 'Group',
      'Marketplace' => 'Market',
      _ => 'Home',
    },
    'houses' => 'Houses',
    'workflows' => 'Requests',
    'campaigns' => 'Campaigns',
    'calculator' => 'Calc',
    'notifications' => 'Alerts',
    'settings' => 'Settings',
    'projects' || 'emissions' => 'Projects',
    'marketplace' => 'Market',
    'dashboard' => 'Stats',
    _ => label.split(' ').first,
  };
}

/// Responsive role-based navigation shell for Desktop/Tablet Sidebar and
/// Mobile Drawer + NavigationBar across all 5 user roles.
class MainShell extends ConsumerStatefulWidget {
  const MainShell({super.key});

  @override
  ConsumerState<MainShell> createState() => _MainShellState();
}

class _MainShellState extends ConsumerState<MainShell> {
  String _selectedId = 'primary';

  List<_NavDestinationItem> _buildDestinations({
    required UserRole role,
    required AppLocalizations l10n,
    required List<SeedSpeciesData>? mappedSpecies,
    required CarbonParameters params,
    required int unreadCount,
  }) {
    final calcPage = Scaffold(
      appBar: AppBar(title: Text(l10n.t('calculator'))),
      body: CalculatorScreen(speciesOptions: mappedSpecies, parameters: params),
    );

    final calculatorItem = _NavDestinationItem(
      id: 'calculator',
      label: l10n.t('calculator'),
      icon: Icons.calculate_outlined,
      selectedIcon: Icons.calculate,
      page: calcPage,
    );

    final notificationsItem = _NavDestinationItem(
      id: 'notifications',
      label: 'Notifications',
      icon: Icons.notifications_outlined,
      selectedIcon: Icons.notifications,
      badgeCount: unreadCount,
      page: const NotificationsScreen(),
    );

    final settingsItem = _NavDestinationItem(
      id: 'settings',
      label: l10n.t('settings'),
      icon: Icons.settings_outlined,
      selectedIcon: Icons.settings,
      page: const SettingsScreen(),
    );

    switch (role) {
      case UserRole.superAdmin:
        return [
          const _NavDestinationItem(
            id: 'primary',
            label: 'Platform Console',
            icon: Icons.admin_panel_settings_outlined,
            selectedIcon: Icons.admin_panel_settings,
            page: SuperAdminDashboardScreen(),
          ),
          const _NavDestinationItem(
            id: 'marketplace',
            label: 'Marketplace',
            icon: Icons.storefront_outlined,
            selectedIcon: Icons.storefront,
            page: MarketplaceScreen(),
          ),
          const _NavDestinationItem(
            id: 'projects',
            label: 'Emissions & Projects',
            icon: Icons.workspace_premium_outlined,
            selectedIcon: Icons.workspace_premium,
            page: EmissionsAndProjectsScreen(initialTab: 1),
          ),
          notificationsItem,
          settingsItem,
        ];

      case UserRole.societyAdmin:
        return [
          _NavDestinationItem(
            id: 'primary',
            label: 'Group / Estate',
            icon: Icons.analytics_outlined,
            selectedIcon: Icons.analytics,
            page: const SocietyDashboardScreen(),
          ),
          _NavDestinationItem(
            id: 'houses',
            label: l10n.t('home'),
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
            page: const HomeScreen(),
          ),
          const _NavDestinationItem(
            id: 'workflows',
            label: 'Areas & Requests',
            icon: Icons.nature_people_outlined,
            selectedIcon: Icons.nature_people,
            page: AreasAndRequestsScreen(),
          ),
          const _NavDestinationItem(
            id: 'campaigns',
            label: 'Campaigns',
            icon: Icons.forest_outlined,
            selectedIcon: Icons.forest,
            page: CampaignsScreen(),
          ),
          const _NavDestinationItem(
            id: 'emissions',
            label: 'Emissions & Projects',
            icon: Icons.co2_outlined,
            selectedIcon: Icons.co2,
            page: EmissionsAndProjectsScreen(),
          ),
          const _NavDestinationItem(
            id: 'marketplace',
            label: 'Marketplace',
            icon: Icons.storefront_outlined,
            selectedIcon: Icons.storefront,
            page: MarketplaceScreen(),
          ),
          calculatorItem,
          notificationsItem,
          settingsItem,
        ];

      case UserRole.poolAdmin:
        return [
          const _NavDestinationItem(
            id: 'primary',
            label: 'Pool Overview',
            icon: Icons.workspaces_outlined,
            selectedIcon: Icons.workspaces,
            page: PoolDashboardScreen(),
          ),
          notificationsItem,
          settingsItem,
        ];

      case UserRole.environmentalOfficer:
        return [
          const _NavDestinationItem(
            id: 'primary',
            label: 'Field Verification',
            icon: Icons.fact_check_outlined,
            selectedIcon: Icons.fact_check,
            page: AreasAndRequestsScreen(),
          ),
          const _NavDestinationItem(
            id: 'houses',
            label: 'Houses & Trees',
            icon: Icons.park_outlined,
            selectedIcon: Icons.park,
            page: HomeScreen(),
          ),
          const _NavDestinationItem(
            id: 'campaigns',
            label: 'Campaigns',
            icon: Icons.forest_outlined,
            selectedIcon: Icons.forest,
            page: CampaignsScreen(),
          ),
          const _NavDestinationItem(
            id: 'emissions',
            label: 'Emissions & Projects',
            icon: Icons.co2_outlined,
            selectedIcon: Icons.co2,
            page: EmissionsAndProjectsScreen(),
          ),
          const _NavDestinationItem(
            id: 'dashboard',
            label: 'Society Analytics',
            icon: Icons.analytics_outlined,
            selectedIcon: Icons.analytics,
            page: SocietyDashboardScreen(),
          ),
          calculatorItem,
          notificationsItem,
          settingsItem,
        ];

      case UserRole.resident:
      case UserRole.commercial:
        return [
          _NavDestinationItem(
            id: 'primary',
            label: l10n.t('home'),
            icon: Icons.home_outlined,
            selectedIcon: Icons.home,
            page: const HomeScreen(),
          ),
          const _NavDestinationItem(
            id: 'workflows',
            label: 'Requests & Issues',
            icon: Icons.assignment_outlined,
            selectedIcon: Icons.assignment,
            page: AreasAndRequestsScreen(),
          ),
          const _NavDestinationItem(
            id: 'campaigns',
            label: 'Campaigns & Adopt',
            icon: Icons.volunteer_activism_outlined,
            selectedIcon: Icons.volunteer_activism,
            page: CampaignsScreen(),
          ),
          calculatorItem,
          notificationsItem,
          settingsItem,
        ];

      case UserRole.carbonCreditBuyer:
        return [
          const _NavDestinationItem(
            id: 'primary',
            label: 'Marketplace',
            icon: Icons.storefront_outlined,
            selectedIcon: Icons.storefront,
            page: MarketplaceScreen(),
          ),
          const _NavDestinationItem(
            id: 'projects',
            label: 'Verified Projects',
            icon: Icons.workspace_premium_outlined,
            selectedIcon: Icons.workspace_premium,
            page: EmissionsAndProjectsScreen(initialTab: 1),
          ),
          notificationsItem,
          settingsItem,
        ];
    }
  }

  @override
  Widget build(BuildContext context) {
    // Keeps local data live for every role (Realtime + foreground refresh).
    ref.watch(realtimeSyncProvider);
    final l10n = AppLocalizations.of(context);
    final session = ref.watch(sessionProvider).value;
    final role = session?.role ?? UserRole.resident;
    final maintenance = ref.watch(maintenanceModeProvider).value;
    if (maintenance != null &&
        maintenance.enabled &&
        role != UserRole.superAdmin) {
      return Scaffold(
        body: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 420),
            child: Card(
              margin: const EdgeInsets.all(24),
              child: Padding(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    const Icon(
                      Icons.construction,
                      size: 56,
                      color: Colors.orange,
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'Platform Maintenance Mode',
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 8),
                    Text(
                      maintenance.message.isNotEmpty
                          ? maintenance.message
                          : 'The platform is currently undergoing scheduled maintenance. Please check back shortly.',
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: () => showSignOutConfirmation(context, ref),
                      icon: const Icon(Icons.logout),
                      label: const Text('Sign Out'),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final speciesList = ref.watch(speciesListProvider).value;
    final growthRates = ref.watch(growthRateMapProvider).value ?? const {};
    final params = ref.watch(carbonParametersProvider).value;
    final unreadCount = ref.watch(unreadNotificationsCountProvider).value ?? 0;
    final themeMode = ref.watch(themeModeProvider);

    final mappedSpecies = speciesList
        ?.map(
          (s) => SeedSpeciesData(
            id: s.id,
            commonName: s.commonName,
            localName: s.localName,
            scientificName: s.scientificName,
            woodDensity: s.woodDensity,
            source: s.source,
            dbhIncrementCmPerYear: growthRates[s.id] ?? 0.6,
            growthSource: 'DB',
          ),
        )
        .toList();

    final items = _buildDestinations(
      role: role,
      l10n: l10n,
      mappedSpecies: mappedSpecies,
      params: params ?? const CarbonParameters(),
      unreadCount: unreadCount,
    );

    final currentIndex = items.indexWhere((e) => e.id == _selectedId);
    final activeIndex = currentIndex >= 0 ? currentIndex : 0;
    final isWide = MediaQuery.of(context).size.width >= 900;

    final bottomBarCount = items.length <= 4 ? items.length : 4;
    final bottomItems = items.take(bottomBarCount).toList();
    final bottomIndex = activeIndex < bottomItems.length ? activeIndex : 0;

    Widget buildSidebar({bool inDrawer = false}) {
      return Container(
        width: 260,
        color: Theme.of(context).colorScheme.surface,
        child: SafeArea(
          child: Column(
            children: [
              Container(
                width: double.infinity,
                padding: const EdgeInsets.all(16),
                color: AppTheme.forestPrimary,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Row(
                      children: [
                        const Icon(Icons.park, color: Colors.white),
                        const SizedBox(width: 8),
                        Expanded(
                          child: Text(
                            session?.society?.name ?? 'Carbon Governance',
                            style: const TextStyle(
                              color: Colors.white,
                              fontWeight: FontWeight.bold,
                              fontSize: 15,
                            ),
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${session?.user?.name ?? ''}\n${role.label}',
                      style: const TextStyle(
                        color: Colors.white70,
                        fontSize: 12,
                      ),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.symmetric(vertical: 8),
                  itemCount: items.length,
                  itemBuilder: (ctx, i) {
                    final item = items[i];
                    final selected = i == activeIndex;
                    return Material(
                      color: Colors.transparent,
                      child: ListTile(
                        selected: selected,
                        selectedTileColor: Theme.of(
                          context,
                        ).colorScheme.primaryContainer.withValues(alpha: 0.45),
                        leading: Icon(selected ? item.selectedIcon : item.icon),
                        title: Text(item.label),
                        trailing: item.badgeCount > 0
                            ? CircleAvatar(
                                radius: 11,
                                backgroundColor: Colors.redAccent,
                                child: Text(
                                  '${item.badgeCount}',
                                  style: const TextStyle(
                                    color: Colors.white,
                                    fontSize: 11,
                                  ),
                                ),
                              )
                            : null,
                        onTap: () {
                          setState(() => _selectedId = item.id);
                          ref.read(refreshCounterProvider.notifier).bump();
                          if (inDrawer) Navigator.pop(ctx);
                        },
                      ),
                    );
                  },
                ),
              ),
              const Divider(height: 1),
              Material(
                color: Colors.transparent,
                child: ListTile(
                  dense: true,
                  leading: Icon(
                    themeMode == ThemeMode.dark
                        ? Icons.dark_mode
                        : Icons.light_mode,
                  ),
                  title: Text(
                    themeMode == ThemeMode.dark
                        ? 'Dark Theme'
                        : 'Light / Auto Theme',
                  ),
                  onTap: () {
                    ref
                        .read(themeModeProvider.notifier)
                        .setThemeMode(
                          themeMode == ThemeMode.dark
                              ? ThemeMode.light
                              : ThemeMode.dark,
                        );
                  },
                ),
              ),
            ],
          ),
        ),
      );
    }

    final pages = IndexedStack(
      index: activeIndex,
      children: items.map((e) => e.page).toList(),
    );
    // Pull-to-refresh backup on every destination: bumps the shared refresh
    // counter, which refetches every watching provider (and the pages' own
    // RefreshIndicators still work where present).
    Widget refreshable(Widget child) => RefreshIndicator(
      onRefresh: () async {
        ref.read(refreshCounterProvider.notifier).bump();
        await Future<void>.delayed(const Duration(milliseconds: 400));
      },
      child: child,
    );

    if (isWide) {
      return Scaffold(
        body: Row(
          children: [
            buildSidebar(),
            const VerticalDivider(width: 1),
            Expanded(child: refreshable(pages)),
          ],
        ),
      );
    }

    return Scaffold(
      drawer: Drawer(child: buildSidebar(inDrawer: true)),
      appBar: AppBar(
        toolbarHeight: 46,
        title: Text('${role.label} • ${items[activeIndex].label}'),
        actions: [
          if (unreadCount > 0)
            IconButton(
              tooltip: 'Notifications',
              onPressed: () => setState(() => _selectedId = 'notifications'),
              icon: Badge(
                label: Text('$unreadCount'),
                child: const Icon(Icons.notifications_outlined),
              ),
            ),
        ],
      ),
      body: refreshable(pages),
      bottomNavigationBar: NavigationBar(
        selectedIndex: bottomIndex,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        onDestinationSelected: (i) {
          setState(() => _selectedId = bottomItems[i].id);
          ref.read(refreshCounterProvider.notifier).bump();
        },
        destinations: bottomItems
            .map(
              (item) => NavigationDestination(
                icon: Icon(item.icon),
                selectedIcon: Icon(item.selectedIcon),
                label: item.compactLabel,
              ),
            )
            .toList(),
      ),
    );
  }
}

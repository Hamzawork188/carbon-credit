import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../data/local/app_database.dart';
import '../providers/app_providers.dart';

/// Public Platform Landing Page:
/// Introduction, How It Works, Live Database Impact Statistics,
/// Verified Marketplace Preview, and Login/Registration CTAs.
class LandingScreen extends ConsumerWidget {
  const LandingScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final statsAsync = ref.watch(platformOverviewProvider);
    final listingsAsync = ref.watch(marketplaceListingsProvider);
    final projectsAsync = ref.watch(carbonProjectsProvider);
    final projectMap = {
      for (final p in (projectsAsync.value ?? const <CarbonProject>[])) p.id: p,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Housing Society Carbon Platform'),
        actions: [
          TextButton(
            onPressed: () => context.go('/login'),
            child: const Text(
              'Sign In / Register',
              style: TextStyle(color: Colors.white, fontWeight: FontWeight.bold),
            ),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(20),
        children: [
          Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 1000),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Card(
                    color: AppTheme.forestPrimary,
                    child: Padding(
                      padding: const EdgeInsets.all(28),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Icon(Icons.park, color: Colors.white, size: 44),
                          const SizedBox(height: 12),
                          Text(
                            'Verified Urban Forestry & Carbon Governance for Housing Societies',
                            style: Theme.of(context)
                                .textTheme
                                .headlineSmall
                                ?.copyWith(
                                  color: Colors.white,
                                  fontWeight: FontWeight.bold,
                                ),
                          ),
                          const SizedBox(height: 10),
                          const Text(
                            'Manage public parks and resident trees, track Chave et al. (2014) biomass '
                            'and annual CO₂e sequestration, record society GHG emissions, and list '
                            'verified carbon projects for transparent corporate offsets.',
                            style: TextStyle(color: Colors.white70, fontSize: 15),
                          ),
                          const SizedBox(height: 18),
                          Wrap(
                            spacing: 12,
                            runSpacing: 8,
                            children: [
                              FilledButton.icon(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Colors.white,
                                  foregroundColor: AppTheme.forestPrimary,
                                ),
                                onPressed: () => context.go('/login'),
                                icon: const Icon(Icons.login),
                                label: const Text('Resident / Buyer Portal'),
                              ),
                              if (AppConstants.enableTestingSeed)
                                OutlinedButton.icon(
                                  style: OutlinedButton.styleFrom(
                                    foregroundColor: Colors.white,
                                    side: const BorderSide(color: Colors.white70),
                                  ),
                                  onPressed: () async {
                                    await ref
                                        .read(sessionProvider.notifier)
                                        .seedTestingDataset();
                                    if (context.mounted) {
                                      ScaffoldMessenger.of(context).showSnackBar(
                                        const SnackBar(
                                          content: Text(
                                            'Testing dataset loaded! Click Resident / Buyer Portal to sign in.',
                                          ),
                                        ),
                                      );
                                    }
                                  },
                                  icon: const Icon(Icons.dataset_outlined),
                                  label: const Text('Seed Live Testing Data'),
                                ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 16),
                  Text(
                    'Live Platform Environmental Impact',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  statsAsync.when(
                    loading: () =>
                        const Center(child: CircularProgressIndicator()),
                    error: (e, _) => Text('Stats unavailable: $e'),
                    data: (s) => Wrap(
                      spacing: 10,
                      runSpacing: 10,
                      children: [
                        _ImpactTile(
                          label: 'Housing Societies',
                          value: '${s.totalSocieties}',
                          icon: Icons.apartment,
                        ),
                        _ImpactTile(
                          label: 'Tracked Trees',
                          value: '${s.totalTrees}',
                          icon: Icons.park,
                        ),
                        _ImpactTile(
                          label: 'Verified Projects',
                          value: '${s.verifiedProjects}',
                          icon: Icons.verified,
                        ),
                        _ImpactTile(
                          label: 'Available Credits (tCO₂e)',
                          value: s.availableCredits.toStringAsFixed(1),
                          icon: Icons.eco,
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'How Governance & Verification Works',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  const Wrap(
                    spacing: 10,
                    runSpacing: 10,
                    children: [
                      _StepCard(
                        step: '1. Society Onboarding',
                        desc:
                            'Residents register and apply for house verification; Society Admins approve properties.',
                      ),
                      _StepCard(
                        step: '2. Officer Verification',
                        desc:
                            'Environmental Officers inspect trees, capture GPS & DBH/height, and approve official records.',
                      ),
                      _StepCard(
                        step: '3. Carbon & Emissions',
                        desc:
                            'Scientific Chave (2014) sequestration vs. operational GHG emissions yields Net Balance.',
                      ),
                      _StepCard(
                        step: '4. Verified Marketplace',
                        desc:
                            'Only independently verified, registry-issued credits can be purchased & retired cleanly.',
                      ),
                    ],
                  ),
                  const SizedBox(height: 20),
                  Text(
                    'Carbon Marketplace Preview',
                    style: Theme.of(context)
                        .textTheme
                        .titleMedium
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  const SizedBox(height: 8),
                  listingsAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (e, _) => Text('Error: $e'),
                    data: (listings) {
                      if (listings.isEmpty) {
                        return const Card(
                          child: Padding(
                            padding: EdgeInsets.all(16),
                            child: Text(
                              'No verified marketplace listings loaded yet. Sign in or load the Testing Dataset above.',
                            ),
                          ),
                        );
                      }
                      return Column(
                        children: listings.take(4).map((l) {
                          final proj = projectMap[l.projectId];
                          return Card(
                            child: ListTile(
                              leading: const Icon(Icons.storefront,
                                  color: AppTheme.forestPrimary),
                              title: Text(proj?.title ?? l.standardName),
                              subtitle: Text(
                                '${l.standardName} • Vintage ${l.vintageYear} • ${l.availableCredits.toStringAsFixed(1)} tCO₂e available',
                              ),
                              trailing: FilledButton(
                                onPressed: () => context.go('/login'),
                                child: Text(
                                  '\$${l.pricePerCreditUsd.toStringAsFixed(2)}/t',
                                ),
                              ),
                            ),
                          );
                        }).toList(),
                      );
                    },
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _ImpactTile extends StatelessWidget {
  const _ImpactTile({
    required this.label,
    required this.value,
    required this.icon,
  });

  final String label;
  final String value;
  final IconData icon;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 230,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Icon(icon, color: AppTheme.forestPrimary, size: 30),
              const SizedBox(width: 12),
              Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    value,
                    style: Theme.of(context)
                        .textTheme
                        .titleLarge
                        ?.copyWith(fontWeight: FontWeight.bold),
                  ),
                  Text(label, style: Theme.of(context).textTheme.bodySmall),
                ],
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _StepCard extends StatelessWidget {
  const _StepCard({required this.step, required this.desc});

  final String step;
  final String desc;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: 235,
      child: Card(
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                step,
                style: const TextStyle(
                  fontWeight: FontWeight.bold,
                  color: AppTheme.forestPrimary,
                ),
              ),
              const SizedBox(height: 6),
              Text(desc, style: Theme.of(context).textTheme.bodySmall),
            ],
          ),
        ),
      ),
    );
  }
}

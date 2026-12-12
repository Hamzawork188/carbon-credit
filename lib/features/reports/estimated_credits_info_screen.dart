import 'package:flutter/material.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';

/// Explains what estimated credits mean and why they are not certified or tradeable (FR-23, Section 14).
class EstimatedCreditsInfoScreen extends StatelessWidget {
  const EstimatedCreditsInfoScreen({super.key});

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: const Text('Estimated Credits Explained'),
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          Card(
            color: AppTheme.softTint(context, Colors.amber.shade50),
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  const Icon(
                    Icons.info_outline,
                    color: AppTheme.warningAmber,
                    size: 28,
                  ),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          AppConstants.estimatedCreditLabel,
                          style:
                              Theme.of(context).textTheme.titleSmall?.copyWith(
                                    fontWeight: FontWeight.bold,
                                    color: AppTheme.warningAmber,
                                  ),
                        ),
                        const SizedBox(height: 6),
                        const Text(
                          'This app provides educational and planning estimates only. It does not issue, verify, or sell legally tradeable carbon credits.',
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          ),
          const SizedBox(height: 8),
          const _InfoSection(
            icon: Icons.timeline,
            title: '1. Stock vs. Annual Capture (Flux)',
            body:
                'Carbon Stock is the total CO₂e stored in existing trees today. '
                'Annual Capture (Flux) is the net new CO₂e added each year. '
                'A carbon credit represents 1 tonne of CO₂e removed per year (flux), not existing stock.',
          ),
          const _InfoSection(
            icon: Icons.tune,
            title: '2. Why Estimates Carry a ±20% Range',
            body:
                'In the Chave et al. (2014) allometric equation, trunk diameter (DBH) is squared. '
                'A 10% measurement error in circumference causes roughly 20% difference in biomass. '
                'Species wood densities in V1 are also placeholders until local forestry values are confirmed.',
          ),
          const _InfoSection(
            icon: Icons.shield_outlined,
            title: '3. Non-Permanence Buffer (20% Default)',
            body:
                'Trees can die, be pruned, or be removed. An illustrative 20% buffer is subtracted from annual capture '
                'before displaying estimated credits.',
          ),
          const _InfoSection(
            icon: Icons.verified_outlined,
            title: '4. What Real Carbon Certification Requires',
            body:
                '• Registration under an accredited standard (e.g., Verra VCS or Gold Standard)\n'
                '• Approved forestry methodology & baseline/additionality proof\n'
                '• Long-term permanence monitoring & independent third-party verification (MRV)\n'
                '• Compliance with national rules (e.g., Pakistan carbon market policy)\n'
                '• Aggregation across many societies via a registered project developer or NGO.',
          ),
        ],
      ),
    );
  }
}

class _InfoSection extends StatelessWidget {
  const _InfoSection({
    required this.icon,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Card(
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Icon(icon, color: AppTheme.accentOf(context)),
                const SizedBox(width: 8),
                Expanded(
                  child: Text(
                    title,
                    style: Theme.of(context).textTheme.titleSmall?.copyWith(
                          fontWeight: FontWeight.bold,
                        ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            Text(body),
          ],
        ),
      ),
    );
  }
}

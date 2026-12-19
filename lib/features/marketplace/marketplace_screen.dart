import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:printing/printing.dart';

import '../../data/local/app_database.dart';
import '../../data/repositories/carbon_repository_workflows.dart';
import '../../domain/models/domain_enums.dart';
import '../../domain/services/authorization_service.dart';
import '../providers/app_providers.dart';

/// Carbon Credit Marketplace for Buyers, Society Admins, and Super Admins.
class MarketplaceScreen extends ConsumerStatefulWidget {
  const MarketplaceScreen({super.key});

  @override
  ConsumerState<MarketplaceScreen> createState() => _MarketplaceScreenState();
}

class _MarketplaceScreenState extends ConsumerState<MarketplaceScreen>
    with SingleTickerProviderStateMixin {
  late final TabController _tabController;
  final _searchCtrl = TextEditingController();

  @override
  void initState() {
    super.initState();
    _tabController = TabController(length: 3, vsync: this);
  }

  @override
  void dispose() {
    _tabController.dispose();
    _searchCtrl.dispose();
    super.dispose();
  }

  Future<void> _purchaseDialog(
    MarketplaceListing listing,
    CarbonProject? project,
  ) async {
    final session = ref.read(sessionProvider).value;
    if (session?.user == null) return;
    final qtyCtrl = TextEditingController(
      text: listing.availableCredits >= 10
          ? '10'
          : listing.availableCredits.toStringAsFixed(1),
    );
    final beneficiaryCtrl = TextEditingController(
      text: (session?.user?.organizationName ?? '').isNotEmpty
          ? session!.user!.organizationName
          : (session?.user?.name ?? ''),
    );
    final reasonCtrl = TextEditingController(
      text: 'Annual voluntary corporate carbon offset',
    );
    var retireNow = false;
    var simPayment = SimulatedPaymentOutcome.success;

    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) {
            final qty = double.tryParse(qtyCtrl.text.trim()) ?? 0;
            final totalUsd = qty * listing.pricePerCreditUsd;
            return AlertDialog(
              title: Text(
                'Purchase Credits: ${project?.title ?? listing.standardName}',
              ),
              content: SingleChildScrollView(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      'Standard: ${listing.standardName} • Vintage ${listing.vintageYear}\n'
                      'Available: ${listing.availableCredits.toStringAsFixed(2)} tCO₂e at '
                      '\$${listing.pricePerCreditUsd.toStringAsFixed(2)}/credit',
                      style: Theme.of(ctx).textTheme.bodySmall,
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: qtyCtrl,
                      keyboardType:
                          const TextInputType.numberWithOptions(decimal: true),
                      onChanged: (_) => setLocal(() {}),
                      decoration: const InputDecoration(
                        labelText: 'Quantity to Purchase (tCO₂e)',
                      ),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: beneficiaryCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Beneficiary Name'),
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: reasonCtrl,
                      decoration:
                          const InputDecoration(labelText: 'Retirement / Offset Note'),
                    ),
                    const SizedBox(height: 10),
                    DropdownButtonFormField<SimulatedPaymentOutcome>(
                      initialValue: simPayment,
                      decoration: const InputDecoration(
                        labelText: 'Testing Payment Gateway Outcome',
                      ),
                      items: SimulatedPaymentOutcome.values
                          .map((o) =>
                              DropdownMenuItem(value: o, child: Text(o.label)))
                          .toList(),
                      onChanged: (v) =>
                          setLocal(() => simPayment = v ?? simPayment),
                    ),
                    if (simPayment == SimulatedPaymentOutcome.success)
                      CheckboxListTile(
                        value: retireNow,
                        contentPadding: EdgeInsets.zero,
                        title: const Text('Retire credits immediately upon payment'),
                        onChanged: (v) =>
                            setLocal(() => retireNow = v ?? false),
                      ),
                    const Divider(),
                    Text(
                      'Authorized Payment Total: \$${totalUsd.toStringAsFixed(2)} USD',
                      style: const TextStyle(fontWeight: FontWeight.bold),
                    ),
                  ],
                ),
              ),
              actions: [
                TextButton(
                  onPressed: () => Navigator.pop(ctx),
                  child: const Text('Cancel'),
                ),
                FilledButton(
                  onPressed: () async {
                    if (qty <= 0) return;
                    debugPrint('[marketplace] confirm clicked qty=$qty');
                    try {
                      final repo = ref.read(repositoryProvider);
                      final purchase = await repo.purchaseCredits(
                        listingId: listing.id,
                        buyerId: session!.user!.id,
                        quantity: qty,
                        beneficiaryName: beneficiaryCtrl.text,
                        retirementReason: reasonCtrl.text,
                        simulatedOutcome: simPayment,
                      );
                      debugPrint('[marketplace] purchase returned ${purchase.invoiceNumber}');
                      ref.read(refreshCounterProvider.notifier).bump();
                      if (ctx.mounted) Navigator.pop(ctx);
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(
                            content: Text(
                              'Order ${purchase.invoiceNumber} submitted. Credits will be issued once Admin verifies payment.',
                            ),
                          ),
                        );
                      }
                    } catch (e) {
                      debugPrint('[marketplace] purchase failed: $e');
                      if (mounted) {
                        ScaffoldMessenger.of(context).showSnackBar(
                          SnackBar(content: Text(e.toString())),
                        );
                      }
                    }
                  },
                  child: const Text('Confirm & Pay'),
                ),
              ],
            );
          },
        ),
      );
    } finally {
      qtyCtrl.dispose();
      beneficiaryCtrl.dispose();
      reasonCtrl.dispose();
    }
  }

  Future<void> _retireDialog(Purchase purchase) async {
    final session = ref.read(sessionProvider).value;
    if (session?.user == null) return;
    final benCtrl = TextEditingController(text: (purchase.beneficiaryName).isNotEmpty ? purchase.beneficiaryName : '');
    final reasonCtrl = TextEditingController(text: (purchase.retirementReason).isNotEmpty ? purchase.retirementReason : '');
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Retire ${purchase.quantity.toStringAsFixed(2)} Credits'),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TextField(
                controller: benCtrl,
                decoration:
                    const InputDecoration(labelText: 'Retirement Beneficiary'),
              ),
              const SizedBox(height: 8),
              TextField(
                controller: reasonCtrl,
                decoration:
                    const InputDecoration(labelText: 'Retirement Purpose'),
              ),
            ],
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                await ref.read(repositoryProvider).retirePurchasedCredits(
                      purchaseId: purchase.id,
                      buyerId: session!.user!.id,
                      beneficiary: benCtrl.text,
                      reason: reasonCtrl.text,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Issue Retirement Certificate'),
            ),
          ],
        ),
      );
    } finally {
      benCtrl.dispose();
      reasonCtrl.dispose();
    }
  }

  Future<void> _disputeDialog(Purchase purchase) async {
    final session = ref.read(sessionProvider).value;
    if (session?.user == null) return;
    final ctrl = TextEditingController();
    try {
      await showDialog<void>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: Text('Support / Dispute (${purchase.invoiceNumber})'),
          content: TextField(
            controller: ctrl,
            maxLines: 3,
            decoration: const InputDecoration(labelText: 'Describe the issue'),
          ),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx),
                child: const Text('Cancel')),
            FilledButton(
              onPressed: () async {
                if (ctrl.text.trim().isEmpty) return;
                await ref.read(repositoryProvider).raisePurchaseDispute(
                      purchaseId: purchase.id,
                      buyerId: session!.user!.id,
                      notes: ctrl.text,
                    );
                ref.read(refreshCounterProvider.notifier).bump();
                if (ctx.mounted) Navigator.pop(ctx);
              },
              child: const Text('Submit Support Ticket'),
            ),
          ],
        ),
      );
    } finally {
      ctrl.dispose();
    }
  }

  Future<void> _downloadInvoice(
    Purchase purchase,
    CarbonProject? project,
    Society? society,
  ) async {
    final bytes = await ref.read(reportServiceProvider).buildPurchaseInvoicePdf(
          purchase: purchase,
          projectTitle: project?.title ?? 'Verified Carbon Project',
          societyName: society?.name ?? purchase.societyId,
        );
    await Printing.sharePdf(
      bytes: bytes,
      filename: '${purchase.invoiceNumber}.pdf',
    );
  }

  Future<void> _adminRemoveListing(MarketplaceListing listing) async {
    final ctrl = TextEditingController();
    var freezeOnly = false;
    try {
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (ctx) => StatefulBuilder(
          builder: (ctx, setLocal) => AlertDialog(
            title: const Text('Remove listing?'),
            content: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                const Text(
                  'Credits already sold are never reversed. '
                  'This action is logged and the society admins are notified.',
                ),
                const SizedBox(height: 8),
                CheckboxListTile(
                  contentPadding: EdgeInsets.zero,
                  value: freezeOnly,
                  title: const Text('Freeze only (keep for later review)'),
                  onChanged: (v) => setLocal(() => freezeOnly = v ?? false),
                ),
                TextField(
                  controller: ctrl,
                  maxLines: 2,
                  decoration: const InputDecoration(labelText: 'Reason *'),
                ),
              ],
            ),
            actions: [
              TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel'),
              ),
              FilledButton(
                onPressed: () {
                  if (ctrl.text.trim().isEmpty) return;
                  Navigator.pop(ctx, true);
                },
                child: const Text('Confirm'),
              ),
            ],
          ),
        ),
      );
      if (confirmed != true) return;
      final actorId = ref.read(sessionProvider).value?.user?.id;
      if (actorId == null) return;
      await ref.read(repositoryProvider).adminRemoveListing(
            listingId: listing.id,
            reason: ctrl.text,
            actorId: actorId,
            freezeOnly: freezeOnly,
          );
      ref.read(refreshCounterProvider.notifier).bump();
      if (mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            content: Text(
              freezeOnly ? 'Listing frozen.' : 'Listing removed.',
            ),
          ),
        );
      }
    } catch (e) {
      if (mounted) {
        ScaffoldMessenger.of(
          context,
        ).showSnackBar(SnackBar(content: Text('Could not update listing: $e')));
      }
    } finally {
      ctrl.dispose();
    }
  }

  @override
  Widget build(BuildContext context) {
    final listingsAsync = ref.watch(marketplaceListingsProvider);
    final projectsAsync = ref.watch(carbonProjectsProvider);
    final societiesAsync = ref.watch(allSocietiesProvider);
    final purchasesAsync = ref.watch(purchasesProvider);
    final retirementsAsync = ref.watch(retirementsProvider);
    final session = ref.watch(sessionProvider).value;
    final canBuy = session != null &&
        AuthorizationService.canPurchaseCredits(
          session.role,
          buyerVerified: session.user?.buyerVerified ?? false,
        );
    final canManageListings =
        session != null && AuthorizationService.canManageListings(session.role);

    final projectMap = {
      for (final p in (projectsAsync.value ?? const [])) p.id: p,
    };
    final societyMap = {
      for (final s in (societiesAsync.value ?? const [])) s.id: s,
    };

    return Scaffold(
      appBar: AppBar(
        title: const Text('Carbon Credit Marketplace'),
        bottom: TabBar(
          controller: _tabController,
          labelColor: Colors.white,
          unselectedLabelColor: Colors.white70,
          indicatorColor: Colors.white,
          tabs: const [
            Tab(icon: Icon(Icons.storefront), text: 'Browse Credits'),
            Tab(icon: Icon(Icons.receipt_long), text: 'Purchases & Invoices'),
            Tab(icon: Icon(Icons.workspace_premium), text: 'Retirements'),
          ],
        ),
      ),
      body: TabBarView(
        controller: _tabController,
        children: [
          // Tab 1: Browse
          Column(
            children: [
              Padding(
                padding: const EdgeInsets.all(16),
                child: TextField(
                  controller: _searchCtrl,
                  onChanged: (_) => setState(() {}),
                  decoration: const InputDecoration(
                    hintText: 'Search projects...',
                    prefixIcon: Icon(Icons.search),
                  ),
                ),
              ),
              Expanded(
                child: listingsAsync.when(
                  loading: () => const Center(child: CircularProgressIndicator()),
                  error: (e, _) => Center(child: Text('Error: $e')),
                  data: (listings) {
                    final query = _searchCtrl.text.toLowerCase();
                    final filtered = listings.where((l) {
                      final p = projectMap[l.projectId];
                      return p != null && p.title.toLowerCase().contains(query);
                    }).toList();

                    if (filtered.isEmpty) {
                      return const Center(child: Text('No credit listings match your search.'));
                    }

                    return ListView.builder(
                      padding: const EdgeInsets.all(16),
                      itemCount: filtered.length,
                      itemBuilder: (ctx, index) {
                        final l = filtered[index];
                        final p = projectMap[l.projectId];
                        return Card(
                          child: ListTile(
                            title: Text(p?.title ?? 'Unknown Project'),
                            subtitle: Text(
                              'Price: \$${l.pricePerCreditUsd}/t • Available: ${l.availableCredits}',
                            ),
                            trailing: Row(
                              mainAxisSize: MainAxisSize.min,
                              children: [
                                if (l.status != 'active')
                                  Padding(
                                    padding: const EdgeInsets.only(right: 6),
                                    child: Chip(
                                      visualDensity: VisualDensity.compact,
                                      label: Text(l.status),
                                    ),
                                  ),
                                if (canBuy && l.status == 'active')
                                  ElevatedButton(
                                    onPressed: () => _purchaseDialog(l, p),
                                    child: const Text('Buy'),
                                  )
                                else if (!canManageListings)
                                  const Chip(
                                    avatar: Icon(Icons.lock_outline, size: 16),
                                    label: Text('Verified buyers only'),
                                  ),
                                if (canManageListings)
                                  PopupMenuButton<String>(
                                    tooltip: 'Listing actions',
                                    onSelected: (value) {
                                      if (value == 'remove') {
                                        _adminRemoveListing(l);
                                      }
                                    },
                                    itemBuilder: (_) => const [
                                      PopupMenuItem(
                                        value: 'remove',
                                        child: Text('Remove / freeze'),
                                      ),
                                    ],
                                  ),
                              ],
                            ),
                          ),
                        );
                      },
                    );
                  },
                ),
              ),
            ],
          ),
          // Tab 2: Purchases
          purchasesAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (purchases) => ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: purchases.length,
              itemBuilder: (ctx, index) {
                final p = purchases[index];
                final canVerifyPayment = session != null &&
                    AuthorizationService.canVerifyBuyerPayment(session.role) &&
                    p.status == PurchaseStatus.requested.dbValue &&
                    p.buyerId != session.user?.id;
                final canRetire = p.status == PurchaseStatus.paid.dbValue;
                final canDispute = p.status != PurchaseStatus.retired.dbValue;
                return Card(
                  child: ListTile(
                    title: Text(p.invoiceNumber),
                    subtitle: Text('Qty: ${p.quantity} • Status: ${p.status}'),
                    trailing: PopupMenuButton<String>(
                      onSelected: (value) async {
                        switch (value) {
                          case 'verify_payment':
                            try {
                              await ref
                                  .read(repositoryProvider)
                                  .confirmPendingPurchase(
                                    purchaseId: p.id,
                                    actorId: session!.user!.id,
                                  );
                              ref.read(refreshCounterProvider.notifier).bump();
                            } catch (e) {
                              if (mounted) {
                                ScaffoldMessenger.of(this.context).showSnackBar(
                                  SnackBar(content: Text('$e')),
                                );
                              }
                            }
                          case 'invoice':
                            _downloadInvoice(
                              p,
                              projectMap[p.projectId],
                              societyMap[p.societyId],
                            );
                          case 'retire':
                            _retireDialog(p);
                          case 'dispute':
                            _disputeDialog(p);
                        }
                      },
                      itemBuilder: (ctx) => [
                        if (canVerifyPayment)
                          const PopupMenuItem(
                            value: 'verify_payment',
                            child: Text('Verify & Approve Payment'),
                          ),
                        const PopupMenuItem(
                          value: 'invoice',
                          child: Text('Download invoice'),
                        ),
                        if (canRetire)
                          const PopupMenuItem(
                            value: 'retire',
                            child: Text('Retire credits'),
                          ),
                        if (canDispute)
                          const PopupMenuItem(
                            value: 'dispute',
                            child: Text('Raise dispute'),
                          ),
                      ],
                    ),
                  ),
                );
              },
            ),
          ),
          // Tab 3: Retirements
          retirementsAsync.when(
            loading: () => const Center(child: CircularProgressIndicator()),
            error: (e, _) => Center(child: Text('Error: $e')),
            data: (retirements) => ListView.builder(
              padding: const EdgeInsets.all(16),
              itemCount: retirements.length,
              itemBuilder: (ctx, index) {
                final r = retirements[index];
                return Card(
                  child: ListTile(
                    title: Text(r.certificateCode),
                    subtitle: Text('Retired for: ${r.beneficiary}'),
                    trailing: const Icon(Icons.verified, color: Colors.green),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

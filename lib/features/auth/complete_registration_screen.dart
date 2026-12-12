import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';

/// Shown once after an OAuth sign-up (e.g. Google) so the user can pick
/// their role and finish their profile. The choice is saved server-side via
/// the complete_my_registration RPC.
class CompleteRegistrationScreen extends ConsumerStatefulWidget {
  const CompleteRegistrationScreen({super.key});

  @override
  ConsumerState<CompleteRegistrationScreen> createState() =>
      _CompleteRegistrationScreenState();
}

class _CompleteRegistrationScreenState
    extends ConsumerState<CompleteRegistrationScreen> {
  final _formKey = GlobalKey<FormState>();
  late final TextEditingController _nameCtrl;
  final _phoneCtrl = TextEditingController();
  final _orgCtrl = TextEditingController();
  final _businessTypeCtrl = TextEditingController();
  final _countryCtrl = TextEditingController(text: 'Pakistan');
  final _addressCtrl = TextEditingController();
  final _contactPersonCtrl = TextEditingController();

  UserRole _role = UserRole.resident;
  BuyerType _buyerType = BuyerType.individual;
  bool _loading = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).value?.user;
    _nameCtrl = TextEditingController(text: user?.name ?? '');
    _phoneCtrl.text = user?.phone ?? '';
    _orgCtrl.text = user?.organizationName ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _phoneCtrl.dispose();
    _orgCtrl.dispose();
    _businessTypeCtrl.dispose();
    _countryCtrl.dispose();
    _addressCtrl.dispose();
    _contactPersonCtrl.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final outcome = await ref.read(sessionProvider.notifier).completeRegistration(
          name: _nameCtrl.text,
          phone: _phoneCtrl.text,
          role: _role,
          buyerType: _buyerType,
          organizationName: _orgCtrl.text,
          businessType: _businessTypeCtrl.text,
          country: _countryCtrl.text,
          address: _addressCtrl.text,
          contactPerson: _contactPersonCtrl.text,
        );
    if (!mounted) return;
    if (outcome.error != null) {
      setState(() {
        _loading = false;
        _error = outcome.error;
      });
    }
    // On success the session refresh flips registrationCompleted and the
    // router navigates away automatically.
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Complete Registration')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Icon(Icons.person_add_alt,
                        size: 48, color: AppTheme.accentOf(context)),
                    const SizedBox(height: 8),
                    Text(
                      'Almost done — tell us who you are',
                      textAlign: TextAlign.center,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                    const SizedBox(height: 20),
                    Card(
                      child: Padding(
                        padding: const EdgeInsets.all(20),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            TextFormField(
                              controller: _nameCtrl,
                              decoration: const InputDecoration(
                                labelText: 'Full Name *',
                                prefixIcon: Icon(Icons.person_outline),
                              ),
                              validator: (v) =>
                                  (v == null || v.trim().isEmpty)
                                      ? 'Enter your name'
                                      : null,
                            ),
                            const SizedBox(height: 12),
                            DropdownButtonFormField<UserRole>(
                              initialValue: _role,
                              decoration: const InputDecoration(
                                labelText: 'Account Type *',
                                prefixIcon: Icon(Icons.badge_outlined),
                              ),
                              items: UserRole.values
                                  .where((r) => r.canPublicSelfRegister)
                                  .map(
                                    (r) => DropdownMenuItem(
                                      value: r,
                                      child: Text(r.label),
                                    ),
                                  )
                                  .toList(),
                              onChanged: (v) =>
                                  setState(() => _role = v ?? UserRole.resident),
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _phoneCtrl,
                              keyboardType: TextInputType.phone,
                              decoration: const InputDecoration(
                                labelText: 'Phone (optional)',
                                prefixIcon: Icon(Icons.phone_outlined),
                              ),
                            ),
                            if (_role == UserRole.commercial) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _orgCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Business / Shop Name *',
                                  prefixIcon: Icon(Icons.storefront_outlined),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                        ? 'Enter your business name'
                                        : null,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _businessTypeCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Business Type',
                                  hintText: 'Retail, Office, Restaurant...',
                                  prefixIcon: Icon(Icons.category_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _addressCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Business Address (optional)',
                                  prefixIcon:
                                      Icon(Icons.location_on_outlined),
                                ),
                              ),
                            ],
                            if (_role == UserRole.carbonCreditBuyer) ...[
                              const SizedBox(height: 12),
                              DropdownButtonFormField<BuyerType>(
                                initialValue: _buyerType,
                                decoration: const InputDecoration(
                                  labelText: 'Buyer Type',
                                  prefixIcon:
                                      Icon(Icons.business_outlined),
                                ),
                                items: BuyerType.values
                                    .map(
                                      (t) => DropdownMenuItem(
                                        value: t,
                                        child: Text(t.label),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) => setState(
                                  () =>
                                      _buyerType = v ?? BuyerType.individual,
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _orgCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Organization (optional)',
                                  prefixIcon: Icon(Icons.corporate_fare),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _contactPersonCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Contact Person (optional)',
                                  prefixIcon:
                                      Icon(Icons.contact_mail_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _addressCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Billing Address (optional)',
                                  prefixIcon:
                                      Icon(Icons.location_on_outlined),
                                ),
                              ),
                            ],
                            if (_role == UserRole.resident) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _countryCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Country',
                                  prefixIcon: Icon(Icons.public),
                                ),
                              ),
                            ],
                            const SizedBox(height: 20),
                            ElevatedButton(
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                        strokeWidth: 2,
                                      ),
                                    )
                                  : const Text('Complete Registration'),
                            ),
                            if (_error != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _error!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                  color: Theme.of(context).colorScheme.error,
                                ),
                              ),
                            ],
                          ],
                        ),
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

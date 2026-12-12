import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _contactController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _orgController = TextEditingController();
  final _businessTypeController = TextEditingController();
  final _countryController = TextEditingController(text: 'Pakistan');
  final _addressController = TextEditingController();
  final _contactPersonController = TextEditingController();

  bool _isSignUp = false;
  bool _loading = false;
  UserRole _selectedRole = UserRole.resident;
  BuyerType _buyerType = BuyerType.individual;
  String? _statusMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _contactController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _orgController.dispose();
    _businessTypeController.dispose();
    _countryController.dispose();
    _addressController.dispose();
    _contactPersonController.dispose();
    super.dispose();
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate()) return;
    if (_loading) return; // block double taps
    setState(() {
      _loading = true;
      _statusMessage = null;
    });

    try {
      final hasSupabase = ref.read(supabaseClientProvider) != null;
      if (!hasSupabase) {
        if (mounted) {
          setState(
            () => _statusMessage = 'Cloud authentication is not configured.',
          );
        }
        return;
      }
      final notifier = ref.read(sessionProvider.notifier);
      String? msg;

      final outcome = await notifier.signInWithSupabaseEmail(
        email: _contactController.text,
        password: _passwordController.text,
        isSignUp: _isSignUp,
        name: _nameController.text,
        phone: _phoneController.text,
        role: _selectedRole,
        buyerType: _buyerType,
        organizationName: _orgController.text,
        businessType: _businessTypeController.text,
        country: _countryController.text,
        address: _addressController.text,
        contactPerson: _contactPersonController.text,
      );
      msg = outcome.error;
      if (outcome.needsEmailVerification && mounted) {
        // The session now carries the pending email; the router gates all
        // other screens and opens the OTP screen.
        context.go('/verify-email');
      }

      if (msg != null && mounted) {
        setState(() => _statusMessage = msg);
      }
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  Future<void> _signInWithGoogle() async {
    if (_loading) return;
    setState(() {
      _loading = true;
      _statusMessage = null;
    });
    try {
      final outcome =
          await ref.read(sessionProvider.notifier).signInWithGoogle();
      if (outcome.error != null && mounted) {
        setState(() => _statusMessage = outcome.error);
      }
      // On web the browser redirects to Google; on return the session is
      // restored and the router sends OAuth sign-ups to role selection.
    } catch (e) {
      if (mounted) setState(() => _statusMessage = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final hasSupabase = ref.watch(supabaseClientProvider) != null;
    if (!_selectedRole.canPublicSelfRegister) {
      _selectedRole = UserRole.resident;
    }
    return Scaffold(
      appBar: AppBar(title: const Text('Sign Up / Sign In')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(
                    Icons.park,
                    size: 56,
                    color: AppTheme.accentOf(context),
                  ),
                  const SizedBox(height: 8),
                  Text(
                    AppConstants.appName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accentOf(context),
                    ),
                  ),
                  const SizedBox(height: 20),
                  Card(
                    child: Padding(
                      padding: const EdgeInsets.all(20),
                      child: Form(
                        key: _formKey,
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            if (_isSignUp) ...[
                              TextFormField(
                                controller: _nameController,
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
                                initialValue: _selectedRole,
                                decoration: const InputDecoration(
                                  labelText: 'Account Type',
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
                                onChanged: (v) => setState(
                                  () => _selectedRole = v ?? UserRole.resident,
                                ),
                              ),
                              if (_selectedRole ==
                                  UserRole.commercial) ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _orgController,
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
                                  controller: _businessTypeController,
                                  decoration: const InputDecoration(
                                    labelText: 'Business Type',
                                    hintText: 'Retail, Office, Restaurant...',
                                    prefixIcon: Icon(Icons.category_outlined),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _addressController,
                                  decoration: const InputDecoration(
                                    labelText: 'Business Address (optional)',
                                    prefixIcon: Icon(
                                      Icons.location_on_outlined,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _countryController,
                                  decoration: const InputDecoration(
                                    labelText: 'Country',
                                    prefixIcon: Icon(Icons.public),
                                  ),
                                ),
                              ],
                              if (_selectedRole ==
                                  UserRole.carbonCreditBuyer) ...[
                                const SizedBox(height: 12),
                                DropdownButtonFormField<BuyerType>(
                                  initialValue: _buyerType,
                                  decoration: const InputDecoration(
                                    labelText: 'Buyer Type',
                                    prefixIcon: Icon(Icons.business_outlined),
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
                                  controller: _orgController,
                                  decoration: const InputDecoration(
                                    labelText: 'Organization (optional)',
                                    prefixIcon: Icon(Icons.corporate_fare),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _contactPersonController,
                                  decoration: const InputDecoration(
                                    labelText: 'Contact Person (optional)',
                                    prefixIcon: Icon(
                                      Icons.contact_mail_outlined,
                                    ),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _countryController,
                                  decoration: const InputDecoration(
                                    labelText: 'Country',
                                    prefixIcon: Icon(Icons.public),
                                  ),
                                ),
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _addressController,
                                  decoration: const InputDecoration(
                                    labelText: 'Billing Address (optional)',
                                    prefixIcon: Icon(
                                      Icons.location_on_outlined,
                                    ),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              controller: _contactController,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Username or Email *',
                                hintText: 'you@example.com',
                                prefixIcon: Icon(Icons.alternate_email),
                              ),
                              validator: (v) {
                                final value = v?.trim() ?? '';
                                if (value.isEmpty) return 'Required';
                                if (_isSignUp && !value.contains('@')) {
                                  return 'Enter a valid email address';
                                }
                                return null;
                              },
                            ),
                            if (_isSignUp) ...[
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _phoneController,
                                keyboardType: TextInputType.phone,
                                decoration: const InputDecoration(
                                  labelText: 'Phone (optional)',
                                  prefixIcon: Icon(Icons.phone_outlined),
                                ),
                              ),
                            ],
                            const SizedBox(height: 12),
                            PasswordField(
                              controller: _passwordController,
                              labelText: 'Password',
                              validator: (v) {
                                if (!_isSignUp &&
                                    (v == null || v.length < 6)) {
                                  return 'Minimum 6 characters';
                                }
                                return null;
                              },
                            ),
                            const SizedBox(height: 24),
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
                                  : const Text('Continue'),
                            ),
                            const SizedBox(height: 12),
                            if (hasSupabase)
                              OutlinedButton.icon(
                                onPressed: _loading ? null : _signInWithGoogle,
                                icon: const Icon(Icons.g_mobiledata, size: 28),
                                label: const Text('Continue with Google'),
                              ),
                            if (!_isSignUp)
                              Align(
                                alignment: Alignment.centerRight,
                                child: TextButton(
                                  onPressed: _loading
                                      ? null
                                      : () => context.go('/forgot-password'),
                                  child: const Text('Forgot password?'),
                                ),
                              ),
                            TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => setState(() {
                                      _isSignUp = !_isSignUp;
                                      _statusMessage = null;
                                    }),
                              child: Text(
                                _isSignUp
                                    ? 'Already registered? Sign In'
                                    : 'New Resident / Commercial / Buyer? Sign Up',
                              ),
                            ),
                            if (_statusMessage != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _statusMessage!,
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
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}

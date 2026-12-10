import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';

enum _AuthMode { cloudEmail, phoneOtp }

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
  final _otpController = TextEditingController();
  final _orgController = TextEditingController();
  final _countryController = TextEditingController(text: 'Pakistan');
  final _addressController = TextEditingController();
  final _contactPersonController = TextEditingController();

  _AuthMode _mode = _AuthMode.cloudEmail;
  bool _isSignUp = false;
  bool _loading = false;
  bool _otpSent = false;
  UserRole _selectedRole = UserRole.resident;
  BuyerType _buyerType = BuyerType.individual;
  String? _statusMessage;

  @override
  void dispose() {
    _nameController.dispose();
    _contactController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _otpController.dispose();
    _orgController.dispose();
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
          setState(() => _statusMessage = 'Cloud authentication is not configured.');
        }
        return;
      }
      final notifier = ref.read(sessionProvider.notifier);
      String? msg;

      if (_mode == _AuthMode.cloudEmail) {
        msg = await notifier.signInWithSupabaseEmail(
          email: _contactController.text,
          password: _passwordController.text,
          isSignUp: _isSignUp,
          name: _nameController.text,
          phone: _phoneController.text,
          role: _selectedRole,
          buyerType: _buyerType,
          organizationName: _orgController.text,
          country: _countryController.text,
          address: _addressController.text,
          contactPerson: _contactPersonController.text,
        );
      } else {
        if (!_otpSent) {
          msg = await notifier.sendPhoneOtp(_contactController.text);
          if (msg == null && mounted) {
            setState(() {
              _otpSent = true;
              _statusMessage = 'OTP sent. Enter the code from SMS.';
            });
          }
        } else {
          msg = await notifier.verifyPhoneOtp(
            phone: _contactController.text,
            token: _otpController.text,
            name: _nameController.text,
            role: _selectedRole,
            organizationName: _orgController.text,
          );
        }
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

  @override
  Widget build(BuildContext context) {
    final hasSupabase = ref.watch(supabaseClientProvider) != null;
    if (!_selectedRole.canPublicSelfRegister) {
      _selectedRole = UserRole.resident;
    }
    final showPassword = _mode != _AuthMode.phoneOtp;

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
                  const Icon(Icons.park, size: 56, color: AppTheme.forestPrimary),
                  const SizedBox(height: 8),
                  Text(
                    AppConstants.appName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                        fontWeight: FontWeight.bold,
                        color: AppTheme.forestPrimary),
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
                            if (hasSupabase) ...[
                              SegmentedButton<_AuthMode>(
                                segments: const [
                                  ButtonSegment(
                                      value: _AuthMode.cloudEmail,
                                      label: Text('Cloud Email')),
                                  ButtonSegment(
                                      value: _AuthMode.phoneOtp,
                                      label: Text('Phone OTP')),
                                ],
                                selected: {_mode},
                                onSelectionChanged: (sel) => setState(() {
                                  _mode = sel.first;
                                  _otpSent = false;
                                }),
                              ),
                              const SizedBox(height: 16),
                            ],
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
                                    .map((r) => DropdownMenuItem(
                                          value: r,
                                          child: Text(r.label),
                                        ))
                                    .toList(),
                                onChanged: (v) => setState(() =>
                                    _selectedRole = v ?? UserRole.resident),
                              ),
                              if (_selectedRole == UserRole.carbonCreditBuyer) ...[
                                const SizedBox(height: 12),
                                DropdownButtonFormField<BuyerType>(
                                  initialValue: _buyerType,
                                  decoration: const InputDecoration(
                                    labelText: 'Buyer Type',
                                    prefixIcon: Icon(Icons.business_outlined),
                                  ),
                                  items: BuyerType.values
                                      .map((t) => DropdownMenuItem(
                                            value: t,
                                            child: Text(t.label),
                                          ))
                                      .toList(),
                                  onChanged: (v) => setState(() =>
                                      _buyerType = v ?? BuyerType.individual),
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
                                    prefixIcon: Icon(Icons.contact_mail_outlined),
                                  ),
                                ),
                              ],
                              const SizedBox(height: 12),
                            ],
                            TextFormField(
                              controller: _contactController,
                              keyboardType: _mode == _AuthMode.phoneOtp
                                  ? TextInputType.phone
                                  : TextInputType.emailAddress,
                              decoration: InputDecoration(
                                labelText: _mode == _AuthMode.phoneOtp
                                    ? 'Phone'
                                    : 'Username or Email *',
                                hintText: _mode == _AuthMode.phoneOtp
                                    ? '+92...'
                                    : 'you@example.com',
                                prefixIcon: const Icon(Icons.alternate_email),
                              ),
                              validator: (v) {
                                final value = v?.trim() ?? '';
                                if (value.isEmpty) return 'Required';
                                if (_isSignUp &&
                                    _mode == _AuthMode.cloudEmail &&
                                    !value.contains('@')) {
                                  return 'Enter a valid email address';
                                }
                                return null;
                              },
                            ),
                            if (_isSignUp &&
                                _mode != _AuthMode.phoneOtp) ...[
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
                            if (showPassword) ...[
                              const SizedBox(height: 12),
                              PasswordField(
                                controller: _passwordController,
                                labelText: 'Password',
                                validator: (v) {
                                  if (!_isSignUp && (v == null || v.length < 6)) {
                                    return 'Minimum 6 characters';
                                  }
                                  return null;
                                },
                              ),
                            ],
                            if (_mode == _AuthMode.phoneOtp) ...[
                              if (_otpSent) ...[
                                const SizedBox(height: 12),
                                TextFormField(
                                  controller: _otpController,
                                  keyboardType: TextInputType.number,
                                  decoration: const InputDecoration(
                                    labelText: 'OTP Code *',
                                    prefixIcon: Icon(Icons.password),
                                  ),
                                  validator: (v) =>
                                      (v == null || v.trim().isEmpty)
                                          ? 'Enter the code'
                                          : null,
                                ),
                              ],
                            ],
                            const SizedBox(height: 24),
                            ElevatedButton(
                              onPressed: _loading ? null : _submit,
                              child: _loading
                                  ? const SizedBox(
                                      height: 20,
                                      width: 20,
                                      child: CircularProgressIndicator(
                                          strokeWidth: 2),
                                    )
                                  : const Text('Continue'),
                            ),
                            TextButton(
                              onPressed: _loading
                                  ? null
                                  : () => setState(() {
                                        _isSignUp = !_isSignUp;
                                        _statusMessage = null;
                                      }),
                              child: Text(_isSignUp
                                  ? 'Already registered? Sign In'
                                  : 'New Resident / Buyer? Sign Up'),
                            ),
                            if (_statusMessage != null) ...[
                              const SizedBox(height: 12),
                              Text(
                                _statusMessage!,
                                textAlign: TextAlign.center,
                                style: TextStyle(
                                    color: Theme.of(context).colorScheme.error),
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

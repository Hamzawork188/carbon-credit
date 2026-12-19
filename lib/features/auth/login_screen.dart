import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:go_router/go_router.dart';

import '../../core/constants/app_constants.dart';
import '../../core/theme/app_theme.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import '../widgets/password_field.dart';
import 'country_region_picker.dart';
import 'signup_location_service.dart';
import 'signup_society_picker.dart';

class LoginScreen extends ConsumerStatefulWidget {
  const LoginScreen({super.key});

  @override
  ConsumerState<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends ConsumerState<LoginScreen> {
  final _formKey = GlobalKey<FormState>();
  final _nameController = TextEditingController();
  final _usernameController = TextEditingController();
  final _contactController = TextEditingController();
  final _phoneController = TextEditingController();
  final _passwordController = TextEditingController();
  final _orgController = TextEditingController();
  final _businessTypeController = TextEditingController();
  final _countryController = TextEditingController(text: 'Pakistan');
  final _regionController = TextEditingController();
  final _districtController = TextEditingController();
  final _cityController = TextEditingController();
  final _addressController = TextEditingController();
  final _contactPersonController = TextEditingController();

  bool _isSignUp = false;
  bool _loading = false;
  UserRole _selectedRole = UserRole.resident;
  BuyerType _buyerType = BuyerType.individual;
  String _jurisdictionType = 'society';
  String? _selectedSocietyId;
  Timer? _usernameCheckTimer;
  bool _usernameChecking = false;
  bool? _usernameAvailable;
  String? _statusMessage;
  bool _findingLocation = false;

  @override
  void initState() {
    super.initState();
    _usernameController.addListener(_scheduleUsernameCheck);
  }

  @override
  void dispose() {
    _nameController.dispose();
    _usernameController.dispose();
    _contactController.dispose();
    _phoneController.dispose();
    _passwordController.dispose();
    _orgController.dispose();
    _businessTypeController.dispose();
    _countryController.dispose();
    _regionController.dispose();
    _districtController.dispose();
    _cityController.dispose();
    _addressController.dispose();
    _contactPersonController.dispose();
    _usernameCheckTimer?.cancel();
    _usernameController.removeListener(_scheduleUsernameCheck);
    super.dispose();
  }

  void _scheduleUsernameCheck() {
    _usernameCheckTimer?.cancel();
    final username = _usernameController.text.trim();
    setState(() {
      _usernameAvailable = null;
      _usernameChecking = false;
    });
    if (!_isSignUp || !RegExp(r'^[a-zA-Z0-9._]{6,30}$').hasMatch(username)) {
      return;
    }
    setState(() => _usernameChecking = true);
    _usernameCheckTimer = Timer(const Duration(milliseconds: 450), () async {
      final client = ref.read(supabaseClientProvider);
      if (client == null) {
        if (mounted) setState(() => _usernameChecking = false);
        return;
      }
      try {
        final result = await client.rpc(
          'is_username_available',
          params: {'p_username': username.toLowerCase()},
        );
        if (!mounted || _usernameController.text.trim() != username) return;
        setState(() {
          _usernameAvailable = result == true;
          _usernameChecking = false;
        });
      } catch (_) {
        if (mounted && _usernameController.text.trim() == username) {
          setState(() => _usernameChecking = false);
        }
      }
    });
  }

  Future<void> _useMyLocation() async {
    if (_findingLocation) return;
    setState(() => _findingLocation = true);
    try {
      final location = await const SignupLocationService().detect();
      if (!mounted) return;
      setState(() {
        _selectedSocietyId = null;
        if (location.country.isNotEmpty)
          _countryController.text = location.country;
        _regionController.text = location.region;
        _districtController.text = location.district;
        _cityController.text = location.city;
        if (location.address.isNotEmpty)
          _addressController.text = location.address;
      });
    } catch (e) {
      if (mounted) setState(() => _statusMessage = '$e');
    } finally {
      if (mounted) setState(() => _findingLocation = false);
    }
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
        username: _usernameController.text,
        password: _passwordController.text,
        isSignUp: _isSignUp,
        name: _nameController.text,
        phone: _phoneController.text,
        role: _selectedRole,
        buyerType: _buyerType,
        organizationName: _orgController.text,
        businessType: _businessTypeController.text,
        country: _countryController.text,
        region: _regionController.text,
        district: _districtController.text,
        city: _cityController.text,
        societyId: _jurisdictionType == 'society' ? _selectedSocietyId : null,
        jurisdictionType: _jurisdictionType,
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
      final outcome = await ref
          .read(sessionProvider.notifier)
          .signInWithGoogle();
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
      appBar: AppBar(title: Text(_isSignUp ? 'Create Account' : 'Sign In')),
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 560),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Icon(Icons.park, size: 56, color: AppTheme.accentOf(context)),
                  const SizedBox(height: 8),
                  Text(
                    _isSignUp ? 'Create your account' : 'Welcome back',
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.headlineMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                      color: AppTheme.accentOf(context),
                    ),
                  ),
                  const SizedBox(height: 4),
                  Text(
                    _isSignUp
                        ? 'Add your details to get started.'
                        : AppConstants.appName,
                    textAlign: TextAlign.center,
                    style: Theme.of(context).textTheme.bodyMedium,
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
                              Text(
                                'Profile details',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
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
                              if (_selectedRole == UserRole.commercial) ...[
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
                            if (_isSignUp) ...[
                              Text(
                                'Location',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 8),
                              CountryRegionPicker(
                                country: _countryController.text,
                                region: _regionController.text,
                                district: _districtController.text,
                                city: _cityController.text,
                                cityController: _cityController,
                                onCountryChanged: (value) => setState(() {
                                  _selectedSocietyId = null;
                                  _countryController.text = value;
                                  _regionController.clear();
                                  _districtController.clear();
                                  _cityController.clear();
                                }),
                                onRegionChanged: (value) => setState(() {
                                  _selectedSocietyId = null;
                                  _regionController.text = value;
                                  _districtController.clear();
                                  _cityController.clear();
                                }),
                                onDistrictChanged: (value) => setState(() {
                                  _selectedSocietyId = null;
                                  _districtController.text = value;
                                  _cityController.clear();
                                }),
                                onCityChanged: (_) => setState(() {
                                  _selectedSocietyId = null;
                                }),
                              ),
                              const SizedBox(height: 8),
                              OutlinedButton.icon(
                                onPressed: _findingLocation
                                    ? null
                                    : _useMyLocation,
                                icon: _findingLocation
                                    ? const SizedBox(
                                        width: 18,
                                        height: 18,
                                        child: CircularProgressIndicator(
                                          strokeWidth: 2,
                                        ),
                                      )
                                    : const Icon(Icons.my_location),
                                label: const Text(
                                  'Use my location to autofill',
                                ),
                              ),
                              Text(
                                'Location is used to look up your address. You can edit every detected field.',
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                              if (_selectedRole.isResidentLike) ...[
                                const SizedBox(height: 12),
                                const Align(
                                  alignment: Alignment.centerLeft,
                                  child: Text(
                                    'Where should your account be managed?',
                                    style: TextStyle(
                                      fontWeight: FontWeight.w600,
                                    ),
                                  ),
                                ),
                                RadioListTile<String>(
                                  contentPadding: EdgeInsets.zero,
                                  value: 'society',
                                  groupValue: _jurisdictionType,
                                  title: const Text(
                                    'I belong to a society / group',
                                  ),
                                  onChanged: (value) => setState(() {
                                    _jurisdictionType = value ?? 'society';
                                  }),
                                ),
                                RadioListTile<String>(
                                  contentPadding: EdgeInsets.zero,
                                  value: 'government',
                                  groupValue: _jurisdictionType,
                                  title: const Text(
                                    'No society — Government / public area',
                                  ),
                                  subtitle: const Text(
                                    'Your region will be managed under its government area.',
                                  ),
                                  onChanged: (value) => setState(() {
                                    _jurisdictionType = value ?? 'government';
                                    _selectedSocietyId = null;
                                  }),
                                ),
                                if (_jurisdictionType == 'society') ...[
                                  const SizedBox(height: 4),
                                  SignupSocietyPicker(
                                    client: ref.watch(supabaseClientProvider),
                                    country: _countryController.text,
                                    region: _regionController.text,
                                    district: _districtController.text,
                                    city: _cityController.text,
                                    value: _selectedSocietyId,
                                    onChanged: (society) => setState(() {
                                      _selectedSocietyId = society?.id;
                                    }),
                                  ),
                                ],
                              ],
                            ],
                            if (_isSignUp) ...[
                              Text(
                                'Account details',
                                style: Theme.of(context).textTheme.titleMedium,
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('signup-username'),
                                controller: _usernameController,
                                textCapitalization: TextCapitalization.none,
                                autocorrect: false,
                                decoration: InputDecoration(
                                  labelText: 'Username *',
                                  hintText: 'e.g. ali.khan7',
                                  prefixIcon: Icon(Icons.alternate_email),
                                  suffixIcon: _usernameChecking
                                      ? const Padding(
                                          padding: EdgeInsets.all(14),
                                          child: SizedBox(
                                            width: 18,
                                            height: 18,
                                            child: CircularProgressIndicator(
                                              strokeWidth: 2,
                                            ),
                                          ),
                                        )
                                      : _usernameAvailable == true
                                      ? const Icon(
                                          Icons.check_circle,
                                          color: Colors.green,
                                        )
                                      : _usernameAvailable == false
                                      ? const Icon(
                                          Icons.error_outline,
                                          color: Colors.red,
                                        )
                                      : null,
                                  helperText: _usernameAvailable == true
                                      ? 'Username is available.'
                                      : _usernameAvailable == false
                                      ? 'Username already taken. Try a unique username.'
                                      : 'At least 6 characters. Must be unique.',
                                  helperMaxLines: 2,
                                ),
                                validator: (v) {
                                  final value = v?.trim() ?? '';
                                  if (!RegExp(
                                    r'^[a-zA-Z0-9._]{6,30}$',
                                  ).hasMatch(value)) {
                                    return 'Use 6–30 letters, numbers, dots or underscores';
                                  }
                                  if (_usernameAvailable == false) {
                                    return 'Username already taken. Try a unique username.';
                                  }
                                  return null;
                                },
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                key: const ValueKey('signup-gmail'),
                                controller: _contactController,
                                keyboardType: TextInputType.emailAddress,
                                textCapitalization: TextCapitalization.none,
                                autocorrect: false,
                                decoration: const InputDecoration(
                                  labelText: 'Gmail address *',
                                  hintText: 'you@gmail.com',
                                  prefixIcon: Icon(Icons.mail_outline),
                                ),
                                validator: (v) =>
                                    RegExp(
                                      r'^[A-Za-z0-9._%+-]+@gmail\.com$',
                                    ).hasMatch(v?.trim() ?? '')
                                    ? null
                                    : 'Enter an address ending in @gmail.com',
                              ),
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
                            if (!_isSignUp)
                              TextFormField(
                                controller: _contactController,
                                keyboardType: TextInputType.emailAddress,
                                autocorrect: false,
                                decoration: const InputDecoration(
                                  labelText: 'Username or Email *',
                                  hintText: 'Your username or email',
                                  prefixIcon: Icon(Icons.alternate_email),
                                ),
                                validator: (v) =>
                                    (v == null || v.trim().isEmpty)
                                    ? 'Enter your username or email'
                                    : null,
                              ),
                            const SizedBox(height: 12),
                            PasswordField(
                              controller: _passwordController,
                              labelText: _isSignUp
                                  ? 'Create password *'
                                  : 'Password *',
                              validator: (v) {
                                if (_isSignUp && (v == null || v.length < 8)) {
                                  return 'Use at least 8 characters';
                                }
                                if (!_isSignUp && (v == null || v.length < 6)) {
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

import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../domain/models/domain_enums.dart';
import '../providers/app_providers.dart';
import 'country_region_picker.dart';
import 'signup_location_service.dart';
import 'signup_society_picker.dart';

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
  final _usernameCtrl = TextEditingController();
  final _phoneCtrl = TextEditingController();
  final _orgCtrl = TextEditingController();
  final _businessTypeCtrl = TextEditingController();
  final _countryCtrl = TextEditingController(text: 'Pakistan');
  final _regionCtrl = TextEditingController();
  final _districtCtrl = TextEditingController();
  final _cityCtrl = TextEditingController();
  final _addressCtrl = TextEditingController();
  final _contactPersonCtrl = TextEditingController();

  UserRole _role = UserRole.resident;
  BuyerType _buyerType = BuyerType.individual;
  String _jurisdictionType = 'society';
  String? _selectedSocietyId;
  bool _loading = false;
  String? _error;
  bool _findingLocation = false;
  Timer? _usernameCheckTimer;
  bool _usernameChecking = false;
  bool? _usernameAvailable;

  @override
  void initState() {
    super.initState();
    final user = ref.read(sessionProvider).value?.user;
    _nameCtrl = TextEditingController(text: user?.name ?? '');
    _phoneCtrl.text = user?.phone ?? '';
    _usernameCtrl.text = user?.username ?? '';
    _orgCtrl.text = user?.organizationName ?? '';
    _countryCtrl.text = user?.country ?? 'Pakistan';
    _regionCtrl.text = user?.region ?? '';
    _districtCtrl.text = user?.district ?? '';
    _cityCtrl.text = user?.city ?? '';
    _addressCtrl.text = user?.address ?? '';
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _usernameCtrl.dispose();
    _phoneCtrl.dispose();
    _orgCtrl.dispose();
    _businessTypeCtrl.dispose();
    _countryCtrl.dispose();
    _regionCtrl.dispose();
    _districtCtrl.dispose();
    _cityCtrl.dispose();
    _addressCtrl.dispose();
    _contactPersonCtrl.dispose();
    _usernameCheckTimer?.cancel();
    super.dispose();
  }

  void _scheduleUsernameCheck(String rawValue) {
    _usernameCheckTimer?.cancel();
    final value = rawValue.trim();
    setState(() {
      _usernameAvailable = null;
      _usernameChecking = false;
    });
    if (!RegExp(r'^[a-zA-Z0-9._]{6,30}$').hasMatch(value)) return;
    setState(() => _usernameChecking = true);
    _usernameCheckTimer = Timer(const Duration(milliseconds: 450), () async {
      final client = ref.read(supabaseClientProvider);
      if (client == null) {
        if (mounted) setState(() => _usernameChecking = false);
        return;
      }
      try {
        final available = await client.rpc(
          'is_username_available',
          params: {'p_username': value.toLowerCase()},
        );
        if (!mounted || _usernameCtrl.text.trim() != value) return;
        setState(() {
          _usernameAvailable = available == true;
          _usernameChecking = false;
        });
      } catch (_) {
        if (mounted && _usernameCtrl.text.trim() == value) {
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
        if (location.country.isNotEmpty) _countryCtrl.text = location.country;
        _regionCtrl.text = location.region;
        _districtCtrl.text = location.district;
        _cityCtrl.text = location.city;
        if (location.address.isNotEmpty) _addressCtrl.text = location.address;
      });
    } catch (e) {
      if (mounted) setState(() => _error = '$e');
    } finally {
      if (mounted) setState(() => _findingLocation = false);
    }
  }

  Future<void> _submit() async {
    if (!_formKey.currentState!.validate() || _loading) return;
    setState(() {
      _loading = true;
      _error = null;
    });
    final outcome = await ref
        .read(sessionProvider.notifier)
        .completeRegistration(
          name: _nameCtrl.text,
          username: _usernameCtrl.text,
          phone: _phoneCtrl.text,
          role: _role,
          buyerType: _buyerType,
          organizationName: _orgCtrl.text,
          businessType: _businessTypeCtrl.text,
          country: _countryCtrl.text,
          region: _regionCtrl.text,
          district: _districtCtrl.text,
          city: _cityCtrl.text,
          societyId: _jurisdictionType == 'society' ? _selectedSocietyId : null,
          jurisdictionType: _jurisdictionType,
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
                    Icon(
                      Icons.person_add_alt,
                      size: 48,
                      color: AppTheme.accentOf(context),
                    ),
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
                              validator: (v) => (v == null || v.trim().isEmpty)
                                  ? 'Enter your name'
                                  : null,
                            ),
                            const SizedBox(height: 12),
                            TextFormField(
                              controller: _usernameCtrl,
                              autocorrect: false,
                              textCapitalization: TextCapitalization.none,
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
                              onChanged: _scheduleUsernameCheck,
                              validator: (v) {
                                if (!RegExp(
                                  r'^[a-zA-Z0-9._]{6,30}$',
                                ).hasMatch(v?.trim() ?? '')) {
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
                              initialValue:
                                  ref
                                      .read(supabaseClientProvider)
                                      ?.auth
                                      .currentUser
                                      ?.email ??
                                  '',
                              readOnly: true,
                              keyboardType: TextInputType.emailAddress,
                              decoration: const InputDecoration(
                                labelText: 'Gmail address',
                                prefixIcon: Icon(Icons.mail_outline),
                              ),
                              validator: (v) =>
                                  (v?.trim().toLowerCase() ?? '').endsWith(
                                    '@gmail.com',
                                  )
                                  ? null
                                  : 'Sign up with an address ending in @gmail.com',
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
                              onChanged: (v) => setState(
                                () => _role = v ?? UserRole.resident,
                              ),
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
                                  prefixIcon: Icon(Icons.location_on_outlined),
                                ),
                              ),
                            ],
                            if (_role == UserRole.carbonCreditBuyer) ...[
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
                                  () => _buyerType = v ?? BuyerType.individual,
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
                                  prefixIcon: Icon(Icons.contact_mail_outlined),
                                ),
                              ),
                              const SizedBox(height: 12),
                              TextFormField(
                                controller: _addressCtrl,
                                decoration: const InputDecoration(
                                  labelText: 'Billing Address (optional)',
                                  prefixIcon: Icon(Icons.location_on_outlined),
                                ),
                              ),
                            ],
                            CountryRegionPicker(
                              country: _countryCtrl.text,
                              region: _regionCtrl.text,
                              district: _districtCtrl.text,
                              city: _cityCtrl.text,
                              cityController: _cityCtrl,
                              onCountryChanged: (value) => setState(() {
                                _selectedSocietyId = null;
                                _countryCtrl.text = value;
                                _regionCtrl.clear();
                                _districtCtrl.clear();
                                _cityCtrl.clear();
                              }),
                              onRegionChanged: (value) => setState(() {
                                _selectedSocietyId = null;
                                _regionCtrl.text = value;
                                _districtCtrl.clear();
                                _cityCtrl.clear();
                              }),
                              onDistrictChanged: (value) => setState(() {
                                _selectedSocietyId = null;
                                _districtCtrl.text = value;
                                _cityCtrl.clear();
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
                              label: const Text('Use my location to autofill'),
                            ),
                            Text(
                              'Location is used to look up your address. You can edit every detected field.',
                              style: Theme.of(context).textTheme.bodySmall,
                            ),
                            if (_role.isResidentLike) ...[
                              const SizedBox(height: 12),
                              const Align(
                                alignment: Alignment.centerLeft,
                                child: Text(
                                  'Where should your account be managed?',
                                  style: TextStyle(fontWeight: FontWeight.w600),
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
                                  country: _countryCtrl.text,
                                  region: _regionCtrl.text,
                                  district: _districtCtrl.text,
                                  city: _cityCtrl.text,
                                  value: _selectedSocietyId,
                                  onChanged: (society) => setState(() {
                                    _selectedSocietyId = society?.id;
                                  }),
                                ),
                              ],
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

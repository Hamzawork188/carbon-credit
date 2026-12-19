import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../core/theme/app_theme.dart';
import '../../data/local/app_database.dart';
import '../../domain/models/domain_enums.dart';
import '../auth/sign_out_confirmation.dart';
import '../auth/country_region_picker.dart';
import '../providers/app_providers.dart';

/// Society onboarding & Resident House Verification application screen.
/// Supports:
/// 1. Residents choosing a society or entering an invite code, submitting
///    house details (house no, block/sector, street, address, owner/tenant),
///    with configurable Testing Mode "Skip CNIC for Testing".
/// 2. Super Admin only: creating a new housing society. Society Admin and
///    Environmental Officer accounts are provisioned by the Super Admin, so
///    residents and buyers cannot self-promote by creating a society.
class SocietyOnboardingScreen extends ConsumerStatefulWidget {
  const SocietyOnboardingScreen({super.key});

  @override
  ConsumerState<SocietyOnboardingScreen> createState() =>
      _SocietyOnboardingScreenState();
}

class _SocietyOnboardingScreenState
    extends ConsumerState<SocietyOnboardingScreen> {
  final _inviteController = TextEditingController();
  final _houseNoController = TextEditingController();
  final _blockController = TextEditingController();
  final _streetController = TextEditingController();
  final _addressController = TextEditingController();
  final _cnicNoteController = TextEditingController();

  final _nameController = TextEditingController();
  final _cityController = TextEditingController();
  final _countryController = TextEditingController(text: 'Pakistan');
  final _regionController = TextEditingController();
  final _districtController = TextEditingController();

  PropertyOwnershipStatus _ownership = PropertyOwnershipStatus.owner;
  bool _skipCnicForTesting = true;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _inviteController.dispose();
    _houseNoController.dispose();
    _blockController.dispose();
    _streetController.dispose();
    _addressController.dispose();
    _cnicNoteController.dispose();
    _nameController.dispose();
    _cityController.dispose();
    _countryController.dispose();
    _regionController.dispose();
    _districtController.dispose();
    super.dispose();
  }

  Future<void> _joinAndApplyHouse({String? presetInviteCode}) async {
    final code = (presetInviteCode ?? _inviteController.text).trim();
    if (code.isEmpty) {
      setState(
        () => _error = 'Please enter or pick a housing society invite code.',
      );
      return;
    }

    setState(() {
      _busy = true;
      _error = null;
    });

    final joined = await ref
        .read(sessionProvider.notifier)
        .joinSocietyByCode(code)
        .catchError((Object e) {
          if (mounted) {
            setState(() {
              _busy = false;
              _error = e.toString().replaceFirst('Exception: ', '');
            });
          }
          return false;
        });
    if (!joined) {
      if (mounted && _error == null) {
        setState(() {
          _busy = false;
          _error = 'No society found with invite code "$code".';
        });
      }
      return;
    }

    final session = ref.read(sessionProvider).value;
    final user = session?.user;
    final society = session?.society;

    // If a Resident / Commercial user provided unit details, submit a pending
    // verification request for the Society Admin to review.
    if (user != null &&
        society != null &&
        session!.role.isResidentLike &&
        _houseNoController.text.trim().isNotEmpty) {
      try {
        final sync = ref.read(syncServiceProvider);
        if (sync.canWriteToServer) {
          // Server-first: the RPC stores the house AND its membership row
          // atomically, so the unit survives logout/re-login on any device.
          await sync.createHouseApplicationRemote(
            societyId: society.id,
            houseNo: _houseNoController.text.trim(),
            block: _blockController.text.trim(),
            streetNo: _streetController.text.trim(),
            propertyAddress: _addressController.text.trim(),
            ownerName:
                session.role.isCommercial && user.organizationName.isNotEmpty
                ? user.organizationName
                : user.name,
            type: session.role.isCommercial ? 'shop' : 'home',
            ownershipStatus: _ownership.dbValue,
            testingIdentitySkipped: _skipCnicForTesting,
          );
        } else {
          await ref
              .read(repositoryProvider)
              .createHouse(
                societyId: society.id,
                houseNo: _houseNoController.text.trim(),
                block: _blockController.text.trim(),
                streetNo: _streetController.text.trim(),
                propertyAddress: _addressController.text.trim(),
                ownerName:
                    session.role.isCommercial &&
                        user.organizationName.isNotEmpty
                    ? user.organizationName
                    : user.name,
                type: session.role.isCommercial ? UnitType.shop : UnitType.home,
                ownershipStatus: _ownership,
                verificationStatus: HouseVerificationStatus.pending,
                testingIdentitySkipped: _skipCnicForTesting,
                userId: user.id,
              );
        }
      } catch (e) {
        if (mounted) {
          setState(() {
            _busy = false;
            _error = 'Could not save the unit: $e';
          });
        }
        return;
      }
      if (_skipCnicForTesting) {
        await ref
            .read(repositoryProvider)
            .upsertUser(
              id: user.id,
              name: user.name,
              emailOrPhone: user.emailOrPhone,
              role: session.role,
              societyId: society.id,
              testingIdentityUnverified: true,
            );
      }
      ref.read(refreshCounterProvider.notifier).bump();
    }

    if (mounted) setState(() => _busy = false);
  }

  Future<void> _createSociety() async {
    if (_nameController.text.trim().isEmpty ||
        _countryController.text.trim().isEmpty ||
        _regionController.text.trim().isEmpty ||
        _cityController.text.trim().isEmpty ||
        (_countryController.text.trim() == 'Pakistan' &&
            _districtController.text.trim().isEmpty)) {
      setState(() => _error = 'Enter the name and complete society location.');
      return;
    }
    setState(() {
      _busy = true;
      _error = null;
    });
    await ref
        .read(sessionProvider.notifier)
        .createSociety(
          name: _nameController.text.trim(),
          city: _cityController.text.trim(),
          region: _regionController.text.trim(),
          district: _districtController.text.trim(),
          country: _countryController.text.trim().isEmpty
              ? 'Pakistan'
              : _countryController.text.trim(),
        );
    if (mounted) setState(() => _busy = false);
  }

  @override
  Widget build(BuildContext context) {
    final session = ref.watch(sessionProvider).value;
    final societiesAsync = ref.watch(allSocietiesProvider);
    final isResident = session?.role.isResidentLike ?? false;
    final isCommercial = session?.role.isCommercial ?? false;
    final profile = session?.user;
    final locationFilteredSocieties = societiesAsync.whenOrNull(
      data: (societies) {
        if (profile == null || profile.country.trim().isEmpty) return societies;
        final country = profile.country.trim().toLowerCase();
        final region = profile.region.trim().toLowerCase();
        final district = profile.district.trim().toLowerCase();
        final city = profile.city.trim().toLowerCase();
        return societies.where((society) {
          final regionMatches =
              region.isEmpty ||
              society.region.trim().toLowerCase() == region ||
              (society.region.isEmpty &&
                  (society.city.trim().toLowerCase() == region ||
                      society.city.trim().toLowerCase() == district));
          final isGovernment = profile.jurisdictionType == 'government';
          final districtMatches =
              district.isEmpty ||
              society.district.trim().toLowerCase() == district ||
              (society.district.trim().isEmpty &&
                  society.city.trim().toLowerCase() == district);
          final cityMatches = district.isNotEmpty
              ? districtMatches
              : city.isEmpty ||
                    society.city.trim().isEmpty ||
                    society.city.trim().toLowerCase() == city;
          return society.country.trim().toLowerCase() == country &&
              regionMatches &&
              cityMatches &&
              society.isGovernmentRegion == isGovernment;
        }).toList();
      },
    );

    return Scaffold(
      appBar: AppBar(
        title: const Text('Join or Create Society'),
        actions: [
          IconButton(
            tooltip: 'Sign out',
            icon: const Icon(Icons.logout),
            onPressed: () => showSignOutConfirmation(context, ref),
          ),
        ],
      ),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_error != null)
            Card(
              color: AppTheme.softTint(context, Colors.red.shade50),
              child: Padding(
                padding: const EdgeInsets.all(12),
                child: Text(
                  _error!,
                  style: TextStyle(color: Colors.red.shade900),
                ),
              ),
            ),
          Card(
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Text(
                    isCommercial
                        ? 'Commercial Society & Unit Application'
                        : isResident
                        ? 'Resident Society & House Application'
                        : 'Join with Invite Code',
                    style: Theme.of(context).textTheme.titleMedium?.copyWith(
                      fontWeight: FontWeight.bold,
                    ),
                  ),
                  const SizedBox(height: 8),
                  const Text(
                    'Enter your society invite code or select an approved society below.',
                  ),
                  const SizedBox(height: 10),
                  societiesAsync.when(
                    loading: () => const SizedBox.shrink(),
                    error: (_, _) => const SizedBox.shrink(),
                    data: (_) =>
                        (locationFilteredSocieties ?? const <Society>[]).isEmpty
                        ? const SizedBox.shrink()
                        : Wrap(
                            spacing: 8,
                            runSpacing: 6,
                            children: locationFilteredSocieties!
                                .map(
                                  (s) => ActionChip(
                                    avatar: const Icon(
                                      Icons.location_city,
                                      size: 16,
                                    ),
                                    label: Text('${s.name} (${s.inviteCode})'),
                                    onPressed: () {
                                      setState(() {
                                        _inviteController.text = s.inviteCode;
                                      });
                                    },
                                  ),
                                )
                                .toList(),
                          ),
                  ),
                  const SizedBox(height: 12),
                  TextField(
                    controller: _inviteController,
                    textCapitalization: TextCapitalization.characters,
                    decoration: const InputDecoration(
                      labelText: 'Invite Code *',
                      hintText: 'e.g. GREEN-LHR1',
                      prefixIcon: Icon(Icons.vpn_key_outlined),
                    ),
                  ),
                  if (isResident) ...[
                    const SizedBox(height: 12),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _houseNoController,
                            decoration: InputDecoration(
                              labelText: isCommercial
                                  ? 'Shop / Office No (e.g. G-12)'
                                  : 'House No (e.g. 14-B)',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child: TextField(
                            controller: _blockController,
                            decoration: const InputDecoration(
                              labelText: 'Block / Sector',
                            ),
                          ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        Expanded(
                          child: TextField(
                            controller: _streetController,
                            decoration: const InputDecoration(
                              labelText: 'Street No',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        Expanded(
                          child:
                              DropdownButtonFormField<PropertyOwnershipStatus>(
                                initialValue: _ownership,
                                decoration: const InputDecoration(
                                  labelText: 'Ownership',
                                ),
                                items: PropertyOwnershipStatus.values
                                    .map(
                                      (o) => DropdownMenuItem(
                                        value: o,
                                        child: Text(o.label),
                                      ),
                                    )
                                    .toList(),
                                onChanged: (v) => setState(
                                  () => _ownership = v ?? _ownership,
                                ),
                              ),
                        ),
                      ],
                    ),
                    const SizedBox(height: 10),
                    TextField(
                      controller: _addressController,
                      decoration: const InputDecoration(
                        labelText: 'Full Property Address',
                      ),
                    ),
                    const SizedBox(height: 8),
                    SwitchListTile(
                      contentPadding: EdgeInsets.zero,
                      title: const Text('Skip CNIC for Testing'),
                      subtitle: Text(
                        _skipCnicForTesting
                            ? 'Account will be marked "Testing / Identity Not Verified".'
                            : 'Attach optional property ownership proof URL below.',
                      ),
                      value: _skipCnicForTesting,
                      onChanged: (v) => setState(() => _skipCnicForTesting = v),
                    ),
                    if (!_skipCnicForTesting)
                      TextField(
                        controller: _cnicNoteController,
                        decoration: const InputDecoration(
                          labelText: 'Proof Document / Reference URL',
                        ),
                      ),
                  ],
                  const SizedBox(height: 12),
                  ElevatedButton(
                    onPressed: _busy ? null : () => _joinAndApplyHouse(),
                    child: Text(
                      isCommercial
                          ? 'Submit Commercial Unit Application'
                          : isResident
                          ? 'Submit House Application for Verification'
                          : 'Join Society',
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (session?.role == UserRole.superAdmin) ...[
            const SizedBox(height: 12),
            Card(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Row(
                      children: [
                        Icon(
                          Icons.apartment,
                          color: AppTheme.accentOf(context),
                        ),
                        const SizedBox(width: 8),
                        Text(
                          'Create a New Society',
                          style: Theme.of(context).textTheme.titleMedium
                              ?.copyWith(fontWeight: FontWeight.bold),
                        ),
                      ],
                    ),
                    const SizedBox(height: 12),
                    TextField(
                      controller: _nameController,
                      decoration: const InputDecoration(
                        labelText: 'Society Name',
                        hintText: 'e.g. Gulberg Greens Cooperative',
                      ),
                    ),
                    const SizedBox(height: 12),
                    CountryRegionPicker(
                      country: _countryController.text,
                      region: _regionController.text,
                      district: _districtController.text,
                      city: _cityController.text,
                      cityController: _cityController,
                      onCountryChanged: (value) => setState(() {
                        _countryController.text = value;
                        _regionController.clear();
                        _districtController.clear();
                        _cityController.clear();
                      }),
                      onRegionChanged: (value) => setState(() {
                        _regionController.text = value;
                        _districtController.clear();
                        _cityController.clear();
                      }),
                      onDistrictChanged: (value) => setState(() {
                        _districtController.text = value;
                        _cityController.clear();
                      }),
                    ),
                    const SizedBox(height: 12),
                    FilledButton(
                      onPressed: _busy ? null : _createSociety,
                      child: const Text('Create Society'),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ],
      ),
    );
  }
}

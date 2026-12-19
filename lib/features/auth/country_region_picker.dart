import 'package:flutter/material.dart';

import '../../domain/data/country_catalog.dart';
import 'admin_location_data.dart';

/// Searchable country and region selectors shared by email and Google signup.
class CountryRegionPicker extends StatelessWidget {
  const CountryRegionPicker({
    super.key,
    required this.country,
    required this.region,
    required this.district,
    required this.city,
    required this.cityController,
    required this.onCountryChanged,
    required this.onRegionChanged,
    required this.onDistrictChanged,
    this.onCityChanged,
  });

  final String country;
  final String region;
  final String district;
  final String city;
  final TextEditingController cityController;
  final ValueChanged<String> onCountryChanged;
  final ValueChanged<String> onRegionChanged;
  final ValueChanged<String> onDistrictChanged;
  final ValueChanged<String>? onCityChanged;

  static String _locationKey(String value) {
    final compact = value
        .toLowerCase()
        .replaceAll('&', 'and')
        .replaceAll(RegExp(r'[^a-z0-9]'), '');
    return switch (compact) {
      'azadjammuandkashmir' || 'azadkashmir' => 'ajk',
      'gilgitbaltistan' => 'gb',
      'islamabadcapitalterritory' || 'islamabad' => 'ict',
      _ => compact,
    };
  }

  static String _regionDisplayName(
    CountryAdministrativeData? catalog,
    AdministrativePlace place,
  ) {
    if (catalog?.countryCode != 'pk') return place.name;
    return switch (place.name.toLowerCase()) {
      'azad kashmir' => 'Azad Jammu and Kashmir',
      'gilgit baltistan' => 'Gilgit-Baltistan',
      'islamabad' => 'Islamabad Capital Territory',
      _ => place.name,
    };
  }

  static const Map<String, List<String>> _commonRegions = {
    'Pakistan': [
      'Azad Jammu and Kashmir',
      'Balochistan',
      'Gilgit-Baltistan',
      'Islamabad Capital Territory',
      'Khyber Pakhtunkhwa',
      'Punjab',
      'Sindh',
    ],
    'United States': [
      'Alabama',
      'Alaska',
      'Arizona',
      'Arkansas',
      'California',
      'Colorado',
      'Connecticut',
      'Delaware',
      'Florida',
      'Georgia',
      'Hawaii',
      'Idaho',
      'Illinois',
      'Indiana',
      'Iowa',
      'Kansas',
      'Kentucky',
      'Louisiana',
      'Maine',
      'Maryland',
      'Massachusetts',
      'Michigan',
      'Minnesota',
      'Mississippi',
      'Missouri',
      'Montana',
      'Nebraska',
      'Nevada',
      'New Hampshire',
      'New Jersey',
      'New Mexico',
      'New York',
      'North Carolina',
      'North Dakota',
      'Ohio',
      'Oklahoma',
      'Oregon',
      'Pennsylvania',
      'Rhode Island',
      'South Carolina',
      'South Dakota',
      'Tennessee',
      'Texas',
      'Utah',
      'Vermont',
      'Virginia',
      'Washington',
      'West Virginia',
      'Wisconsin',
      'Wyoming',
    ],
    'Canada': [
      'Alberta',
      'British Columbia',
      'Manitoba',
      'New Brunswick',
      'Newfoundland and Labrador',
      'Northwest Territories',
      'Nova Scotia',
      'Nunavut',
      'Ontario',
      'Prince Edward Island',
      'Quebec',
      'Saskatchewan',
      'Yukon',
    ],
    'India': [
      'Andhra Pradesh',
      'Arunachal Pradesh',
      'Assam',
      'Bihar',
      'Chhattisgarh',
      'Goa',
      'Gujarat',
      'Haryana',
      'Himachal Pradesh',
      'Jharkhand',
      'Karnataka',
      'Kerala',
      'Madhya Pradesh',
      'Maharashtra',
      'Manipur',
      'Meghalaya',
      'Mizoram',
      'Nagaland',
      'Odisha',
      'Punjab',
      'Rajasthan',
      'Sikkim',
      'Tamil Nadu',
      'Telangana',
      'Tripura',
      'Uttar Pradesh',
      'Uttarakhand',
      'West Bengal',
      'Delhi',
      'Jammu and Kashmir',
    ],
    'United Kingdom': ['England', 'Northern Ireland', 'Scotland', 'Wales'],
    'Australia': [
      'Australian Capital Territory',
      'New South Wales',
      'Northern Territory',
      'Queensland',
      'South Australia',
      'Tasmania',
      'Victoria',
      'Western Australia',
    ],
    'Bangladesh': [
      'Barisal',
      'Chittagong',
      'Dhaka',
      'Khulna',
      'Mymensingh',
      'Rajshahi',
      'Rangpur',
      'Sylhet',
    ],
  };

  @override
  Widget build(BuildContext context) {
    final administrativeData = country.isEmpty
        ? Future<CountryAdministrativeData?>.value(null)
        : AdminLocationDataService.instance.loadCountry(country);
    return Column(
      children: [
        _SearchableSelectionField(
          label: 'Country *',
          value: country,
          options: supportedCountries,
          icon: Icons.public,
          onSelected: (value) {
            onCountryChanged(value);
            onRegionChanged('');
            onDistrictChanged('');
            cityController.clear();
          },
          validator: (value) => supportedCountries.contains(value)
              ? null
              : 'Choose a country from the list',
        ),
        const SizedBox(height: 12),
        FutureBuilder<CountryAdministrativeData?>(
          future: administrativeData,
          builder: (context, snapshot) {
            final catalog = snapshot.data;
            final catalogRegions =
                catalog?.regions ?? const <AdministrativePlace>[];
            final regionOptions = catalogRegions.isNotEmpty
                ? catalogRegions
                      .map((place) => _regionDisplayName(catalog, place))
                      .toList()
                : (_commonRegions[country] ?? const <String>[]);
            AdministrativePlace? selectedRegion;
            for (final place in catalogRegions) {
              if (_locationKey(place.name) == _locationKey(region)) {
                selectedRegion = place;
                break;
              }
            }
            final districtOptions = catalog == null
                ? const <String>[]
                : catalog.districts
                      .where((place) {
                        if (region.isEmpty) return false;
                        if (selectedRegion != null &&
                            place.parentId.isNotEmpty) {
                          return place.parentId == selectedRegion.id;
                        }
                        return _locationKey(place.parentName) ==
                            _locationKey(region);
                      })
                      .map((place) => place.name)
                      .toList();
            final hasDistrictLevel =
                catalog == null || catalog.levels.length > 1;
            final regionLabel = country == 'Pakistan'
                ? 'Province / Territory *'
                : '${catalog != null && catalog.levels.isNotEmpty ? catalog.levels.first.label : 'State / Province / Region'} *';
            final districtLabel = catalog != null && catalog.levels.length > 1
                ? catalog.levels[1].label
                : 'District / County';

            return Column(
              children: [
                _SearchableSelectionField(
                  label: regionLabel,
                  value: region,
                  options: regionOptions,
                  icon: Icons.location_on_outlined,
                  allowCustom: true,
                  onSelected: (value) {
                    onRegionChanged(value);
                    onDistrictChanged('');
                    cityController.clear();
                  },
                  validator: (value) => (value == null || value.trim().isEmpty)
                      ? 'Choose or enter your region'
                      : null,
                ),
                if (hasDistrictLevel) ...[
                  const SizedBox(height: 12),
                  _SearchableSelectionField(
                    label: districtLabel,
                    value: district,
                    options: districtOptions,
                    icon: Icons.map_outlined,
                    allowCustom: true,
                    enabled: region.trim().isNotEmpty,
                    helperText: region.trim().isEmpty
                        ? 'Choose a region first'
                        : null,
                    onSelected: onDistrictChanged,
                    validator: (_) => null,
                  ),
                ],
                if (snapshot.connectionState == ConnectionState.waiting &&
                    catalog == null)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: LinearProgressIndicator(minHeight: 2),
                  )
                else if (country.isNotEmpty && catalog == null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: Padding(
                      padding: const EdgeInsets.only(top: 6),
                      child: Text(
                        'Location list unavailable. You can enter it manually.',
                        style: Theme.of(context).textTheme.bodySmall,
                      ),
                    ),
                  ),
              ],
            );
          },
        ),
        const SizedBox(height: 12),
        TextFormField(
          key: const ValueKey('signup-city'),
          controller: cityController,
          onChanged: onCityChanged,
          textCapitalization: TextCapitalization.words,
          decoration: const InputDecoration(
            labelText: 'City *',
            hintText: 'Enter your city or locality',
            prefixIcon: Icon(Icons.location_city_outlined),
          ),
          validator: (value) => value == null || value.trim().isEmpty
              ? 'Enter your city, town or village'
              : null,
        ),
      ],
    );
  }
}

class _SearchableSelectionField extends StatelessWidget {
  const _SearchableSelectionField({
    required this.label,
    required this.value,
    required this.options,
    required this.icon,
    required this.onSelected,
    this.allowCustom = false,
    this.enabled = true,
    this.helperText,
    this.validator,
  });

  final String label;
  final String value;
  final List<String> options;
  final IconData icon;
  final ValueChanged<String> onSelected;
  final bool allowCustom;
  final bool enabled;
  final String? helperText;
  final String? Function(String?)? validator;

  Future<String?> _open(BuildContext context) async {
    return showDialog<String>(
      context: context,
      builder: (context) => _SelectionDialog(
        title: label,
        options: options,
        initialValue: value,
        allowCustom: allowCustom,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    return FormField<String>(
      // Location autofill can update these fields after the form has mounted.
      // Re-key so FormField's cached initial value follows the controllers.
      key: ValueKey('$label:$value'),
      initialValue: value,
      validator: validator,
      builder: (field) => InkWell(
        onTap: enabled
            ? () async {
                final selected = await _open(context);
                if (selected != null) {
                  onSelected(selected);
                  field.didChange(selected);
                }
              }
            : null,
        borderRadius: BorderRadius.circular(12),
        child: InputDecorator(
          decoration: InputDecoration(
            labelText: label,
            prefixIcon: Icon(icon),
            suffixIcon: const Icon(Icons.search),
            helperText: helperText,
            enabled: enabled,
            errorText: field.errorText,
          ),
          child: Text(value.isEmpty ? 'Select' : value),
        ),
      ),
    );
  }
}

class _SelectionDialog extends StatefulWidget {
  const _SelectionDialog({
    required this.title,
    required this.options,
    required this.initialValue,
    required this.allowCustom,
  });

  final String title;
  final List<String> options;
  final String initialValue;
  final bool allowCustom;

  @override
  State<_SelectionDialog> createState() => _SelectionDialogState();
}

class _SelectionDialogState extends State<_SelectionDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final filtered = widget.options
        .where((item) => item.toLowerCase().contains(query))
        .toList(growable: false);
    final custom =
        widget.allowCustom &&
        query.isNotEmpty &&
        !widget.options.any((item) => item.toLowerCase() == query);
    return AlertDialog(
      title: Text(widget.title),
      content: SizedBox(
        width: 420,
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Type to search',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: ListView.builder(
                itemCount: filtered.length + (custom ? 1 : 0),
                itemBuilder: (context, index) {
                  if (custom && index == 0) {
                    return ListTile(
                      leading: const Icon(Icons.add_location_alt_outlined),
                      title: Text('Use "${_search.text.trim()}"'),
                      onTap: () => Navigator.pop(context, _search.text.trim()),
                    );
                  }
                  final item = filtered[index - (custom ? 1 : 0)];
                  return ListTile(
                    title: Text(item),
                    trailing: item == widget.initialValue
                        ? const Icon(Icons.check)
                        : null,
                    onTap: () => Navigator.pop(context, item),
                  );
                },
              ),
            ),
            if (filtered.isEmpty && !custom)
              const Padding(
                padding: EdgeInsets.all(16),
                child: Text('No matching options.'),
              ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: const Text('Cancel'),
        ),
      ],
    );
  }
}

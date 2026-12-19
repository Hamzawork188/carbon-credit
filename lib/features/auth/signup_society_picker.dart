import 'dart:async';

import 'package:flutter/material.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

class SignupSociety {
  const SignupSociety({
    required this.id,
    required this.name,
    required this.city,
    this.region = '',
    this.district = '',
  });

  final String id;
  final String name;
  final String city;
  final String region;
  final String district;

  factory SignupSociety.fromJson(Map<String, dynamic> json) => SignupSociety(
    id: (json['id'] ?? '').toString(),
    name: (json['name'] ?? '').toString(),
    city: (json['city'] ?? '').toString(),
    region: (json['region'] ?? '').toString(),
    district: (json['district'] ?? '').toString(),
  );
}

class SignupSocietyPicker extends StatefulWidget {
  const SignupSocietyPicker({
    super.key,
    required this.client,
    required this.country,
    required this.region,
    required this.district,
    required this.city,
    required this.value,
    required this.onChanged,
  });

  final SupabaseClient? client;
  final String country;
  final String region;
  final String district;
  final String city;
  final String? value;
  final ValueChanged<SignupSociety?> onChanged;

  @override
  State<SignupSocietyPicker> createState() => _SignupSocietyPickerState();
}

class _SignupSocietyPickerState extends State<SignupSocietyPicker> {
  Timer? _debounce;
  Future<List<SignupSociety>>? _societies;
  String? _queryKey;
  String? _error;

  String get _locationKey {
    final base =
        '${widget.country.trim().toLowerCase()}|'
        '${widget.region.trim().toLowerCase()}';
    final district = widget.district.trim().toLowerCase();
    // District matching already returns every society in that district. City
    // edits must not trigger the same lookup repeatedly while the user types.
    if (district.length >= 2) return '$base|district:$district';
    final city = widget.city.trim().toLowerCase();
    if (city.length >= 2) return '$base|city:$city';
    return '$base|region';
  }

  @override
  void initState() {
    super.initState();
    _scheduleSearch(immediate: true);
  }

  @override
  void didUpdateWidget(covariant SignupSocietyPicker oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (_locationKey != _queryKey) _scheduleSearch();
  }

  @override
  void dispose() {
    _debounce?.cancel();
    super.dispose();
  }

  void _scheduleSearch({bool immediate = false}) {
    _debounce?.cancel();
    _queryKey = _locationKey;
    _societies = null;
    _error = null;
    if (mounted) setState(() {});
    if (widget.country.trim().isEmpty || widget.region.trim().isEmpty) {
      return;
    }
    if (widget.client == null) {
      _error = 'Society search is unavailable. Try again when connected.';
      _societies = Future.value(const <SignupSociety>[]);
      return;
    }
    Future<List<SignupSociety>> request() async {
      try {
        final district = widget.district.trim();
        final city = widget.city.trim();
        final response = await widget.client!.rpc(
          'list_signup_societies',
          params: {
            'p_country': widget.country.trim(),
            'p_region': widget.region.trim(),
            'p_district': district,
            'p_city': district.length >= 2 || city.length < 2 ? '' : city,
          },
        );
        return (response as List)
            .whereType<Map>()
            .map((row) => SignupSociety.fromJson(row.cast<String, dynamic>()))
            .toList(growable: false);
      } catch (error) {
        _error = error is PostgrestException
            ? 'Society search is temporarily unavailable.'
            : 'Could not load societies. Try again shortly.';
        return const <SignupSociety>[];
      }
    }

    void load() {
      if (!mounted || _queryKey != _locationKey) return;
      setState(() => _societies = request());
    }

    if (immediate) {
      load();
    } else {
      final delay = widget.district.trim().length >= 2
          ? const Duration(milliseconds: 100)
          : const Duration(milliseconds: 400);
      _debounce = Timer(delay, load);
    }
  }

  Future<SignupSociety?> _choose(List<SignupSociety> societies) async {
    return showDialog<SignupSociety>(
      context: context,
      builder: (context) =>
          _SignupSocietyDialog(societies: societies, selectedId: widget.value),
    );
  }

  @override
  Widget build(BuildContext context) {
    if (widget.country.trim().isEmpty || widget.region.trim().isEmpty) {
      return const Align(
        alignment: Alignment.centerLeft,
        child: Padding(
          padding: EdgeInsets.only(bottom: 8),
          child: Text('Select your country and region to find societies.'),
        ),
      );
    }
    final future = _societies;
    if (future == null) {
      return const Padding(
        padding: EdgeInsets.symmetric(vertical: 8),
        child: LinearProgressIndicator(minHeight: 2),
      );
    }
    return FutureBuilder<List<SignupSociety>>(
      future: future,
      builder: (context, snapshot) {
        if (snapshot.connectionState == ConnectionState.waiting) {
          return const Padding(
            padding: EdgeInsets.symmetric(vertical: 8),
            child: LinearProgressIndicator(minHeight: 2),
          );
        }
        final options = snapshot.data ?? const <SignupSociety>[];
        final selected = options.where((item) => item.id == widget.value);
        final selectedSociety = selected.isEmpty ? null : selected.first;
        final message =
            _error ??
            (options.isEmpty
                ? 'No registered societies were found for this area. Choose the government area below.'
                : null);
        return FormField<String>(
          key: ValueKey('signup-society-${widget.value}-$_queryKey'),
          initialValue: widget.value,
          validator: (_) => widget.value == null
              ? 'Select a society or choose No society — Government / public area'
              : null,
          builder: (field) => Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              InkWell(
                onTap: options.isEmpty
                    ? null
                    : () async {
                        final choice = await _choose(options);
                        if (choice == null) return;
                        widget.onChanged(choice);
                        field.didChange(choice.id);
                      },
                borderRadius: BorderRadius.circular(12),
                child: InputDecorator(
                  decoration: InputDecoration(
                    labelText: 'Search and select your society *',
                    prefixIcon: const Icon(Icons.apartment_outlined),
                    suffixIcon: const Icon(Icons.search),
                    enabled: options.isNotEmpty,
                    errorText: field.errorText,
                  ),
                  child: Text(
                    selectedSociety == null
                        ? (options.isEmpty ? 'No matching societies' : 'Select')
                        : selectedSociety.name,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                  ),
                ),
              ),
              if (message != null)
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    message,
                    style: Theme.of(context).textTheme.bodySmall,
                  ),
                ),
            ],
          ),
        );
      },
    );
  }
}

class _SignupSocietyDialog extends StatefulWidget {
  const _SignupSocietyDialog({required this.societies, this.selectedId});

  final List<SignupSociety> societies;
  final String? selectedId;

  @override
  State<_SignupSocietyDialog> createState() => _SignupSocietyDialogState();
}

class _SignupSocietyDialogState extends State<_SignupSocietyDialog> {
  final _search = TextEditingController();

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final query = _search.text.trim().toLowerCase();
    final matches = widget.societies
        .where(
          (item) => '${item.name} ${item.city} ${item.district} ${item.region}'
              .toLowerCase()
              .contains(query),
        )
        .toList(growable: false);
    return AlertDialog(
      title: const Text('Choose your society'),
      content: SizedBox(
        width: 440,
        height: 440,
        child: Column(
          children: [
            TextField(
              controller: _search,
              autofocus: true,
              decoration: const InputDecoration(
                prefixIcon: Icon(Icons.search),
                hintText: 'Search societies',
              ),
              onChanged: (_) => setState(() {}),
            ),
            const SizedBox(height: 8),
            Expanded(
              child: matches.isEmpty
                  ? const Center(child: Text('No matching society.'))
                  : ListView.builder(
                      itemCount: matches.length,
                      itemBuilder: (context, index) {
                        final item = matches[index];
                        return ListTile(
                          leading: const Icon(Icons.apartment_outlined),
                          title: Text(item.name),
                          subtitle: Text(
                            [item.city, item.district, item.region]
                                .where((value) => value.trim().isNotEmpty)
                                .toSet()
                                .join(' · '),
                          ),
                          trailing: item.id == widget.selectedId
                              ? const Icon(Icons.check)
                              : null,
                          onTap: () => Navigator.pop(context, item),
                        );
                      },
                    ),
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

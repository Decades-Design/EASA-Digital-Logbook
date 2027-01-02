import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

import '../../domain/model/aerodrome.dart';
import '../../domain/model/geo_coordinate.dart';
import '../entry/widgets/entry_section_label.dart';
import '../entry/widgets/entry_top_bar.dart';
import '../providers/repository_providers.dart';
import '../widgets/neu.dart';
import '../widgets/neu_field.dart';
import '../widgets/save_once.dart';

/// #63: "User-defined aerodromes for strips absent from the dataset, with
/// manual coordinates." Only [name] and a position are required — an ICAO
/// code is exactly what a private strip or unlicensed field usually
/// doesn't have (see [Aerodrome]'s own dartdoc).
class AddCustomAerodromeScreen extends ConsumerStatefulWidget {
  const AddCustomAerodromeScreen({super.key, this.prefillName});

  /// Carries over whatever the pilot already typed in the picker's search
  /// box — most of the time that's the strip's name, so retyping it here
  /// would be pure busywork.
  final String? prefillName;

  @override
  ConsumerState<AddCustomAerodromeScreen> createState() =>
      _AddCustomAerodromeScreenState();
}

class _AddCustomAerodromeScreenState
    extends ConsumerState<AddCustomAerodromeScreen>
    with SaveOnce {
  late final TextEditingController _nameController;
  final _icaoController = TextEditingController();
  final _iataController = TextEditingController();
  final _latController = TextEditingController();
  final _lonController = TextEditingController();
  final _elevationController = TextEditingController();
  final _countryController = TextEditingController();

  String? _error;

  @override
  void initState() {
    super.initState();
    _nameController = TextEditingController(text: widget.prefillName ?? '');
  }

  @override
  void dispose() {
    _nameController.dispose();
    _icaoController.dispose();
    _iataController.dispose();
    _latController.dispose();
    _lonController.dispose();
    _elevationController.dispose();
    _countryController.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final name = _nameController.text.trim();
    if (name.isEmpty) {
      setState(() => _error = 'Name is required.');
      return;
    }
    final lat = double.tryParse(_latController.text.trim());
    final lon = double.tryParse(_lonController.text.trim());
    if (lat == null || lon == null) {
      setState(() => _error = 'Latitude and longitude are required.');
      return;
    }

    final GeoCoordinate position;
    try {
      position = GeoCoordinate(latitude: lat, longitude: lon);
    } on ArgumentError catch (e) {
      setState(() => _error = e.message.toString());
      return;
    }

    final aerodrome = Aerodrome(
      icaoCode: _icaoController.text.trim().isEmpty
          ? null
          : _icaoController.text.trim().toUpperCase(),
      iataCode: _iataController.text.trim().isEmpty
          ? null
          : _iataController.text.trim().toUpperCase(),
      name: name,
      position: position,
      elevationFt: int.tryParse(_elevationController.text.trim()),
      isoCountry: _countryController.text.trim().isEmpty
          ? null
          : _countryController.text.trim().toUpperCase(),
    );

    await ref.read(customAerodromeRepositoryProvider).upsert(aerodrome);
    if (mounted) Navigator.of(context).pop(aerodrome);
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: SafeArea(
        child: Column(
          children: [
            EntryTopBar(
              title: 'New aerodrome',
              onSaveDraft: () => saveOnce(_save),
              saveLabel: 'Save',
            ),
            Expanded(
              child: ListView(
                padding: EdgeInsets.zero,
                children: [
                  if (_error != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 10),
                      child: NeuNote(_error!),
                    ),
                  EntrySection(
                    label: 'Identity',
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        NeuTextField(
                          label: 'Name',
                          controller: _nameController,
                          hint: "Wicker's Field",
                        ),
                        const SizedBox(height: 14),
                        EntryGrid(
                          columns: 3,
                          children: [
                            NeuTextField(
                              label: 'ICAO code',
                              controller: _icaoController,
                              hint: 'optional',
                              mono: true,
                              autocorrect: false,
                              textCapitalization: TextCapitalization.characters,
                            ),
                            NeuTextField(
                              label: 'IATA code',
                              controller: _iataController,
                              hint: 'optional',
                              mono: true,
                              autocorrect: false,
                              textCapitalization: TextCapitalization.characters,
                            ),
                            NeuTextField(
                              label: 'Country',
                              controller: _countryController,
                              hint: 'e.g. GB',
                              mono: true,
                              autocorrect: false,
                              textCapitalization: TextCapitalization.characters,
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  EntrySection(
                    label: 'Position',
                    child: EntryGrid(
                      children: [
                        NeuTextField(
                          label: 'Latitude',
                          controller: _latController,
                          hint: '51.4706',
                          mono: true,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                        ),
                        NeuTextField(
                          label: 'Longitude',
                          controller: _lonController,
                          hint: '-0.461941',
                          mono: true,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                            decimal: true,
                          ),
                        ),
                        NeuTextField(
                          label: 'Elevation (ft)',
                          controller: _elevationController,
                          hint: 'optional',
                          mono: true,
                          keyboardType: const TextInputType.numberWithOptions(
                            signed: true,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const SizedBox(height: 32),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

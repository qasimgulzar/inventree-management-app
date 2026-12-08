import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'api.dart';
import 'kicad.dart';
import 'photo_utils.dart';
import 'settings.dart';

class AddPartResult {
  final Part part;

  const AddPartResult(this.part);
}

class AddPartScreen extends StatefulWidget {
  final AppSettings settings;
  final PartsApi partsApi;

  /// Optional seeds used by tests; when null the data is fetched on screen load.
  final List<ParameterTemplate>? initialTemplates;
  final KicadDataset? initialDataset;

  const AddPartScreen({
    super.key,
    required this.settings,
    required this.partsApi,
    this.initialTemplates,
    this.initialDataset,
  });

  @override
  State<AddPartScreen> createState() => _AddPartScreenState();
}

class _NoCategoryChoice {
  const _NoCategoryChoice();
}

class _CategoryRow {
  final PartCategory category;
  final int depth;

  const _CategoryRow(this.category, this.depth);
}

class _ParamWriteOutcome {
  final List<String> failures;

  const _ParamWriteOutcome(this.failures);
}

class _NoneChoice {
  const _NoneChoice();
}

class _ManualChoice {
  const _ManualChoice();
}

class _AddPartScreenState extends State<AddPartScreen> {
  late final PartsApi _partsApi = widget.partsApi;
  late final CategoriesApi _categoriesApi = CategoriesApi(widget.settings);
  late final ParametersApi _parametersApi = ParametersApi(widget.settings);
  final ImagePicker _picker = ImagePicker();

  final TextEditingController _name = TextEditingController();
  final TextEditingController _description = TextEditingController();
  final TextEditingController _ipn = TextEditingController();

  List<PartCategory> _categories = const [];
  bool _categoriesLoading = true;
  String? _categoryError;

  List<ParameterTemplate> _templates = const [];
  String? _templatesError;
  KicadDataset? _dataset;
  String? _datasetError;

  PartCategory? _category;
  ComponentType _type = ComponentType.other;
  bool _typeTouched = false;

  final Map<int, TextEditingController> _paramText = {};
  final Map<int, bool> _paramBool = {};
  final Map<int, String?> _paramChoice = {};
  final List<ParameterTemplate> _extraTemplates = [];

  Uint8List? _photo;
  bool _saving = false;
  int? _createdPk;
  String? _nameError;
  List<String> _paramFailures = const [];

  @override
  void initState() {
    super.initState();
    _templates = widget.initialTemplates ?? const [];
    _dataset = widget.initialDataset;
    _load();
  }

  @override
  void dispose() {
    _name.dispose();
    _description.dispose();
    _ipn.dispose();
    for (final controller in _paramText.values) {
      controller.dispose();
    }
    super.dispose();
  }

  Future<void> _load() async {
    final tasks = <Future<void>>[_loadCategories()];
    if (widget.initialTemplates == null) tasks.add(_loadTemplates());
    if (widget.initialDataset == null) tasks.add(_loadDataset());
    await Future.wait<void>(tasks);
    if (_type != ComponentType.other) _setTypeState(_type);
  }

  Future<void> _loadCategories() async {
    setState(() {
      _categoriesLoading = true;
      _categoryError = null;
    });
    try {
      final categories = await _categoriesApi.listAll();
      if (!mounted) return;
      setState(() {
        _categories = categories;
        _categoriesLoading = false;
      });
    } catch (e) {
      if (!mounted) return;
      setState(() {
        _categoryError = e.toString();
        _categoriesLoading = false;
      });
    }
  }

  Future<void> _loadTemplates() async {
    try {
      final templates = await _parametersApi
          .ensureTemplates(ParametersApi.corePartTemplateNames);
      if (!mounted) return;
      setState(() {
        _templates = templates;
        _templatesError = null;
        if (_type != ComponentType.other) _setTypeState(_type);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _templatesError = e.toString());
    }
  }

  Future<void> _loadDataset() async {
    try {
      final dataset = await KicadDataset.load();
      if (!mounted) return;
      setState(() {
        _dataset = dataset;
        _datasetError = null;
        if (_type != ComponentType.other) _setTypeState(_type);
      });
    } catch (e) {
      if (!mounted) return;
      setState(() => _datasetError = e.toString());
    }
  }

  // ---------------------------------------------------------------------------
  // Category picker

  String _categoryPath(PartCategory category) {
    final byPk = {for (final c in _categories) c.pk: c};
    final parts = <String>[];
    PartCategory? current = category;
    var guard = 0;
    while (current != null && guard < 20) {
      parts.insert(0, current.name);
      final parentPk = current.parent;
      current = parentPk == null ? null : byPk[parentPk];
      guard++;
    }
    return parts.join(' / ');
  }

  int _categoryDepth(PartCategory category) {
    final byPk = {for (final c in _categories) c.pk: c};
    var depth = 0;
    int? parentPk = category.parent;
    var guard = 0;
    while (parentPk != null && byPk[parentPk] != null && guard < 20) {
      depth++;
      parentPk = byPk[parentPk]!.parent;
      guard++;
    }
    return depth;
  }

  List<_CategoryRow> _filteredCategories(String query) {
    final q = query.trim().toLowerCase();
    final rows = <_CategoryRow>[];
    for (final category in _categories) {
      if (q.isNotEmpty && !_categoryPath(category).toLowerCase().contains(q)) {
        continue;
      }
      rows.add(_CategoryRow(category, _categoryDepth(category)));
    }
    rows.sort((a, b) => _categoryPath(a.category)
        .toLowerCase()
        .compareTo(_categoryPath(b.category).toLowerCase()));
    return rows;
  }

  Future<void> _pickCategory() async {
    if (_categoriesLoading) {
      _snack('Categories are still loading');
      return;
    }
    if (_categoryError != null) {
      final retry = await showDialog<bool>(
        context: context,
        builder: (ctx) => AlertDialog(
          title: const Text('Could not load categories'),
          content: Text(_categoryError!),
          actions: [
            TextButton(
                onPressed: () => Navigator.pop(ctx, false),
                child: const Text('Cancel')),
            FilledButton(
                onPressed: () => Navigator.pop(ctx, true),
                child: const Text('Retry')),
          ],
        ),
      );
      if (retry == true) _loadCategories();
      return;
    }

    final search = TextEditingController();
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final rows = _filteredCategories(search.text);
          return SafeArea(
            child: FractionallySizedBox(
              heightFactor: 0.8,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      controller: search,
                      decoration: InputDecoration(
                        hintText: 'Search categories',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        border: const OutlineInputBorder(),
                        suffixIcon: search.text.isEmpty
                            ? null
                            : IconButton(
                                icon: const Icon(Icons.clear),
                                onPressed: () {
                                  search.clear();
                                  setSheet(() {});
                                },
                              ),
                      ),
                      onChanged: (_) => setSheet(() {}),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        ListTile(
                          leading: const Icon(Icons.block),
                          title: const Text('No category'),
                          onTap: () => Navigator.pop(
                              ctx, const _NoCategoryChoice()),
                        ),
                        const Divider(height: 1),
                        for (final row in rows)
                          ListTile(
                            contentPadding: EdgeInsets.only(
                              left: 16.0 + row.depth * 16,
                              right: 16,
                            ),
                            leading: const Icon(Icons.folder_outlined,
                                size: 20),
                            title: Text(row.category.name),
                            subtitle: row.depth > 0
                                ? Text(_categoryPath(row.category))
                                : null,
                            onTap: () =>
                                Navigator.pop(ctx, row.category),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    search.dispose();
    if (!mounted || result == null) return;
    setState(() {
      if (result is _NoCategoryChoice) {
        _category = null;
      } else if (result is PartCategory) {
        _category = result;
        if (!_typeTouched) _setTypeState(_typeForName(result.name));
      }
    });
  }

  // ---------------------------------------------------------------------------
  // Component type and KiCad-backed parameter values

  ComponentType _typeForName(String name) {
    final n = name.toLowerCase();
    if (n.contains('resistor')) return ComponentType.resistor;
    if (n.contains('capacitor')) return ComponentType.capacitor;
    return ComponentType.other;
  }

  bool _isTemplateNamed(ParameterTemplate template, String name) =>
      template.isPartTemplate &&
      template.name.trim().toLowerCase() == name;

  bool _isSymbolTemplate(ParameterTemplate template) =>
      _isTemplateNamed(template, 'symbol');

  bool _isFootprintTemplate(ParameterTemplate template) =>
      _isTemplateNamed(template, 'footprint');

  ParameterTemplate? _coreTemplate(String name) {
    for (final template in _templates) {
      if (_isTemplateNamed(template, name)) return template;
    }
    return null;
  }

  void _setTypeState(ComponentType type) {
    _type = type;
    final dataset = _dataset;
    if (dataset == null) return;

    final symbolTemplate = _coreTemplate('symbol');
    if (symbolTemplate != null) {
      final raw = (_paramText[symbolTemplate.pk]?.text ?? '').trim();
      final valid = dataset
          .symbolsForPicker(type)
          .any((s) => s.displayName == raw);
      final known = dataset.symbolByDisplayName(raw) != null;
      if (raw.isEmpty || (known && !valid)) {
        final preferred = type == ComponentType.resistor
            ? 'R'
            : type == ComponentType.capacitor
                ? 'C'
                : null;
        final symbol = preferred == null
            ? null
            : dataset
                .symbolsFor(type)
                .where((s) => s.name == preferred)
                .firstOrNull;
        _controllerFor(symbolTemplate).text = symbol?.displayName ?? '';
      }
    }

    final footprintTemplate = _coreTemplate('footprint');
    if (footprintTemplate != null) {
      final raw = (_paramText[footprintTemplate.pk]?.text ?? '').trim();
      if (raw.isNotEmpty &&
          dataset.footprints.any((f) => f.displayName == raw) &&
          !_footprintOptions().contains(raw)) {
        _controllerFor(footprintTemplate).text = '';
      }
    }
  }

  String _kicadValue(String templateName) {
    final template = _coreTemplate(templateName);
    if (template == null) return '';
    return (_paramText[template.pk]?.text ?? '').trim();
  }

  List<String> _symbolOptions() {
    final dataset = _dataset;
    if (dataset == null) return const [];
    return dataset
        .symbolsForPicker(_type)
        .map((s) => s.displayName)
        .toList();
  }

  List<String> _footprintOptions() {
    final dataset = _dataset;
    if (dataset == null) return const [];
    final symbol = dataset.symbolByDisplayName(_kicadValue('symbol'));
    return dataset
        .footprintsForPicker(_type, symbol: symbol)
        .map((f) => f.displayName)
        .toList();
  }

  void _setKicadValue(ParameterTemplate template, String value) {
    setState(() => _controllerFor(template).text = value);
  }

  Future<void> _promptManualValue(ParameterTemplate template,
      {required bool symbol}) async {
    var draft = _paramText[template.pk]?.text ?? '';
    final value = await showDialog<String>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text('${template.name} value'),
        content: TextFormField(
          initialValue: draft,
          autofocus: true,
          decoration: InputDecoration(
            hintText: symbol
                ? 'e.g. Device:R'
                : 'e.g. Resistor_SMD:R_0603_1608Metric',
            border: const OutlineInputBorder(),
          ),
          onChanged: (v) => draft = v,
          onFieldSubmitted: (v) => Navigator.pop(ctx, v),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, draft),
            child: const Text('Set'),
          ),
        ],
      ),
    );
    if (!mounted || value == null) return;
    _setKicadValue(template, value.trim());
  }

  // ---------------------------------------------------------------------------
  // Photo

  Future<void> _pickPhoto() async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              leading: const Icon(Icons.photo_camera),
              title: const Text('Take photo'),
              onTap: () => Navigator.pop(ctx, ImageSource.camera),
            ),
            ListTile(
              leading: const Icon(Icons.photo_library),
              title: const Text('Choose from gallery'),
              onTap: () => Navigator.pop(ctx, ImageSource.gallery),
            ),
          ],
        ),
      ),
    );
    if (source == null) return;

    final XFile? shot;
    try {
      shot = await _picker.pickImage(source: source);
    } catch (e) {
      _snack('Could not open camera/gallery: $e', error: true);
      return;
    }
    if (shot == null) return;

    final Uint8List? webp = await compressToWebp(shot.path);
    if (webp == null || webp.isEmpty) {
      _snack('WebP conversion failed', error: true);
      return;
    }
    if (!mounted) return;
    setState(() => _photo = webp);
  }

  // ---------------------------------------------------------------------------
  // Parameters

  List<ParameterTemplate> get _visibleTemplates {
    final result = <ParameterTemplate>[];
    final seen = <int>{};
    void add(ParameterTemplate template) {
      if (seen.add(template.pk)) result.add(template);
    }

    for (final name in const ['symbol', 'footprint', 'value']) {
      final template = _coreTemplate(name);
      if (template != null) add(template);
    }
    final categoryPks = _category?.parameters ?? const <int>[];
    for (final template in _templates) {
      if (categoryPks.contains(template.pk)) add(template);
    }
    for (final template in _extraTemplates) {
      add(template);
    }
    return result;
  }

  TextEditingController _controllerFor(ParameterTemplate template) {
    return _paramText.putIfAbsent(template.pk, TextEditingController.new);
  }

  String? _valueFor(ParameterTemplate template) {
    if (_isSymbolTemplate(template) || _isFootprintTemplate(template)) {
      final text = _paramText[template.pk]?.text.trim();
      return (text == null || text.isEmpty) ? null : text;
    }
    if (template.checkbox) {
      return (_paramBool[template.pk] ?? false) ? 'true' : null;
    }
    if (template.choices.isNotEmpty) {
      final choice = _paramChoice[template.pk];
      return (choice == null || choice.isEmpty) ? null : choice;
    }
    final text = _paramText[template.pk]?.text.trim();
    return (text == null || text.isEmpty) ? null : text;
  }

  Future<void> _addParameter() async {
    if (_templatesError != null) {
      _snack('Parameter templates unavailable', error: true);
      return;
    }
    final visiblePks = _visibleTemplates.map((t) => t.pk).toSet();
    final options = _templates
        .where((t) => t.enabled && t.isPartTemplate && !visiblePks.contains(t.pk))
        .toList()
      ..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    if (options.isEmpty) {
      _snack('No more templates to add');
      return;
    }

    final search = TextEditingController();
    final picked = await showModalBottomSheet<ParameterTemplate>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final q = search.text.trim().toLowerCase();
          final matches =
              options.where((t) => q.isEmpty || t.name.toLowerCase().contains(q));
          return SafeArea(
            child: FractionallySizedBox(
              heightFactor: 0.7,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      controller: search,
                      decoration: const InputDecoration(
                        hintText: 'Search parameter templates',
                        prefixIcon: Icon(Icons.search),
                        isDense: true,
                        border: OutlineInputBorder(),
                      ),
                      onChanged: (_) => setSheet(() {}),
                    ),
                  ),
                  Expanded(
                    child: ListView(
                      children: [
                        for (final template in matches)
                          ListTile(
                            title: Text(template.name),
                            subtitle: template.description == null
                                ? null
                                : Text(template.description!),
                            onTap: () =>
                                Navigator.pop(ctx, template),
                          ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    search.dispose();
    if (!mounted || picked == null) return;
    setState(() => _extraTemplates.add(picked));
  }

  // ---------------------------------------------------------------------------
  // Save

  Future<void> _save() async {
    final name = _name.text.trim();
    if (name.isEmpty) {
      setState(() => _nameError = 'Name is required');
      return;
    }
    setState(() {
      _saving = true;
      _nameError = null;
      _paramFailures = const [];
    });
    try {
      final Part part;
      if (_createdPk == null) {
        part = await _partsApi.createPart(
          name: name,
          description: _description.text.trim(),
          ipn: _ipn.text.trim(),
          categoryPk: _category?.pk,
          image: _photo,
        );
        _createdPk = part.pk;
      } else {
        part = await _partsApi.updatePart(
          _createdPk!,
          name: name,
          description: _description.text.trim(),
          ipn: _ipn.text.trim(),
          categoryPk: _category?.pk,
        );
      }

      final outcome = await _writeParameters(part.pk);
      if (!mounted) return;
      if (outcome.failures.isEmpty) {
        Navigator.of(context).pop(AddPartResult(part));
        return;
      }
      setState(() => _paramFailures = outcome.failures);
      _snack(
        'Part saved, but some parameters failed: '
        '${outcome.failures.join(', ')}',
        error: true,
      );
    } on ApiException catch (e) {
      final fieldError = e.fieldErrors?['name']?.firstOrNull;
      if (fieldError != null && mounted) {
        setState(() => _nameError = fieldError);
      }
      _snack(e.message, error: true);
    } catch (e) {
      _snack('Save failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }

  Future<_ParamWriteOutcome> _writeParameters(int modelId) async {
    final failures = <String>[];

    Map<int, PartParameter> byTemplate;
    try {
      final existing = await _parametersApi.listForPart(modelId);
      byTemplate = {for (final p in existing) p.template: p};
    } catch (e) {
      return const _ParamWriteOutcome(
          ['(could not load existing values)']);
    }

    Future<void> write(ParameterTemplate template, String value) async {
      try {
        final current = byTemplate[template.pk];
        if (current == null) {
          byTemplate[template.pk] = await _parametersApi.create(
            template: template.pk,
            modelId: modelId,
            data: value,
          );
        } else if (current.data != value) {
          byTemplate[template.pk] =
              await _parametersApi.update(current.pk, value);
        }
      } on ApiException catch (e) {
        if (e.status == 400) {
          try {
            final fresh = await _parametersApi.listForPart(modelId);
            byTemplate = {for (final p in fresh) p.template: p};
            final current = byTemplate[template.pk];
            if (current != null) {
              byTemplate[template.pk] =
                  await _parametersApi.update(current.pk, value);
              return;
            }
          } catch (_) {
            // Fall through and record the failure.
          }
        }
        failures.add(template.name);
      } catch (_) {
        failures.add(template.name);
      }
    }

    for (final template in _visibleTemplates) {
      final value = _valueFor(template);
      if (value == null) continue;
      await write(template, value);
    }

    return _ParamWriteOutcome(failures);
  }

  void _snack(String message, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(message),
      backgroundColor: error ? Colors.red.shade700 : null,
    ));
  }

  // ---------------------------------------------------------------------------
  // Build

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Add part')),
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 560),
            child: ListView(
              padding: const EdgeInsets.all(16),
              children: [
                _buildPhotoCard(theme),
                const SizedBox(height: 16),
                TextField(
                  controller: _name,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: InputDecoration(
                    labelText: 'Name *',
                    errorText: _nameError,
                    border: const OutlineInputBorder(),
                  ),
                  onChanged: (_) {
                    if (_nameError != null) {
                      setState(() => _nameError = null);
                    }
                  },
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _description,
                  minLines: 2,
                  maxLines: 4,
                  textCapitalization: TextCapitalization.sentences,
                  decoration: const InputDecoration(
                    labelText: 'Description',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                TextField(
                  controller: _ipn,
                  decoration: const InputDecoration(
                    labelText: 'IPN',
                    border: OutlineInputBorder(),
                  ),
                ),
                const SizedBox(height: 12),
                _buildCategoryField(theme),
                const SizedBox(height: 16),
                Text('Component type', style: theme.textTheme.titleSmall),
                const SizedBox(height: 8),
                SegmentedButton<ComponentType>(
                  segments: [
                    for (final type in ComponentType.values)
                      ButtonSegment<ComponentType>(
                        value: type,
                        label: Text(type.label),
                      ),
                  ],
                  selected: {_type},
                  onSelectionChanged: (selection) {
                    setState(() {
                      _typeTouched = true;
                      _setTypeState(selection.first);
                    });
                  },
                ),
                const SizedBox(height: 8),
                const Divider(),
                _buildParameters(theme),
                if (_paramFailures.isNotEmpty)
                  _buildFailureBanner(theme),
              ],
            ),
          ),
        ),
      ),
      bottomNavigationBar: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 12),
          child: FilledButton.icon(
            onPressed: _saving ? null : _save,
            icon: _saving
                ? const SizedBox(
                    width: 18,
                    height: 18,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  )
                : const Icon(Icons.save),
            label: Text(_createdPk == null ? 'Save part' : 'Retry'),
          ),
        ),
      ),
    );
  }

  Widget _buildPhotoCard(ThemeData theme) {
    final photo = _photo;
    if (photo == null) {
      return InkWell(
        onTap: _saving ? null : _pickPhoto,
        borderRadius: BorderRadius.circular(12),
        child: Container(
          height: 160,
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: theme.colorScheme.outlineVariant),
          ),
          child: Column(
            mainAxisAlignment: MainAxisAlignment.center,
            children: [
              Icon(Icons.add_a_photo_outlined,
                  size: 36, color: theme.colorScheme.primary),
              const SizedBox(height: 8),
              const Text('Add photo'),
              const SizedBox(height: 4),
              Text(
                'Camera or gallery · compressed to WebP',
                style: theme.textTheme.bodySmall,
              ),
            ],
          ),
        ),
      );
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: Image.memory(
            photo,
            height: 160,
            width: double.infinity,
            fit: BoxFit.cover,
          ),
        ),
        Row(
          children: [
            Text(
              'WebP · ${(photo.length / 1024).toStringAsFixed(0)} KB',
              style: theme.textTheme.bodySmall,
            ),
            const Spacer(),
            TextButton.icon(
              onPressed: _saving ? null : _pickPhoto,
              icon: const Icon(Icons.swap_horiz),
              label: const Text('Replace'),
            ),
            TextButton.icon(
              onPressed:
                  _saving ? null : () => setState(() => _photo = null),
              icon: const Icon(Icons.delete_outline),
              label: const Text('Remove'),
            ),
          ],
        ),
      ],
    );
  }

  Widget _buildCategoryField(ThemeData theme) {
    final label =
        _category == null ? 'No category' : _categoryPath(_category!);
    return InkWell(
      onTap: _saving ? null : _pickCategory,
      borderRadius: BorderRadius.circular(4),
      child: InputDecorator(
        decoration: InputDecoration(
          labelText: 'Category',
          border: const OutlineInputBorder(),
          suffixIcon: _categoriesLoading
              ? const Padding(
                  padding: EdgeInsets.all(12),
                  child: SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(strokeWidth: 2),
                  ),
                )
              : const Icon(Icons.arrow_drop_down),
        ),
        child: Text(label),
      ),
    );
  }

  Widget _buildKicadRow(ParameterTemplate template, {required bool symbol}) {
    final raw = (_paramText[template.pk]?.text ?? '').trim();
    final options = symbol ? _symbolOptions() : _footprintOptions();
    final helper = _dataset == null
        ? (_datasetError == null
            ? 'Loading KiCad libraries…'
            : 'KiCad libraries unavailable — enter manually')
        : options.isEmpty
            ? 'No matching options — enter manually'
            : template.description ??
                '${options.length} ${symbol ? 'symbols' : 'footprints'}';

    if (_type == ComponentType.other) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: InkWell(
          onTap: _saving
              ? null
              : () => _pickKicadOption(
                    template,
                    symbol: symbol,
                    options: options,
                  ),
          borderRadius: BorderRadius.circular(4),
          child: InputDecorator(
            decoration: InputDecoration(
              labelText: template.name,
              helperText: helper,
              helperMaxLines: 2,
              suffixText: template.units,
              suffixIcon: const Icon(Icons.arrow_drop_down),
              border: const OutlineInputBorder(),
            ),
            child: Text(
              raw.isEmpty ? '—' : raw,
              overflow: TextOverflow.ellipsis,
            ),
          ),
        ),
      );
    }

    final custom = raw.isNotEmpty && !options.contains(raw);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: DropdownButtonFormField<Object>(
        key: ValueKey('kicad-${template.pk}-${_type.name}-$raw'),
        initialValue: raw.isEmpty ? const _NoneChoice() : raw,
        isExpanded: true,
        decoration: InputDecoration(
          labelText: template.name,
          helperText: helper,
          helperMaxLines: 2,
          suffixText: template.units,
          border: const OutlineInputBorder(),
        ),
        items: [
          const DropdownMenuItem<Object>(
            value: _NoneChoice(),
            child: Text('—'),
          ),
          for (final option in options)
            DropdownMenuItem<Object>(
              value: option,
              child: Text(option, overflow: TextOverflow.ellipsis),
            ),
          if (custom)
            DropdownMenuItem<Object>(
              value: raw,
              child: Text(raw, overflow: TextOverflow.ellipsis),
            ),
          const DropdownMenuItem<Object>(
            value: _ManualChoice(),
            child: Text('Enter manually…'),
          ),
        ],
        onChanged: _saving
            ? null
            : (value) {
                if (value is _NoneChoice) {
                  _setKicadValue(template, '');
                } else if (value is _ManualChoice) {
                  _promptManualValue(template, symbol: symbol);
                } else if (value is String) {
                  _setKicadValue(template, value);
                }
              },
      ),
    );
  }

  /// Searchable picker for the very large "Other" option lists, where a
  /// dropdown menu would be unusable.
  Future<void> _pickKicadOption(
    ParameterTemplate template, {
    required bool symbol,
    required List<String> options,
  }) async {
    final raw = (_paramText[template.pk]?.text ?? '').trim();
    final custom = raw.isNotEmpty && !options.contains(raw);
    final lowered = [for (final option in options) option.toLowerCase()];
    var query = '';
    final result = await showModalBottomSheet<Object>(
      context: context,
      isScrollControlled: true,
      builder: (ctx) => StatefulBuilder(
        builder: (ctx, setSheet) {
          final needle = query.trim().toLowerCase();
          final matches = <String>[
            for (var i = 0; i < options.length; i++)
              if (needle.isEmpty || lowered[i].contains(needle)) options[i],
          ];
          final headerCount = custom ? 4 : 3;
          return SafeArea(
            child: FractionallySizedBox(
              heightFactor: 0.85,
              child: Column(
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                    child: TextField(
                      decoration: InputDecoration(
                        hintText:
                            'Search ${symbol ? 'symbols' : 'footprints'}',
                        prefixIcon: const Icon(Icons.search),
                        isDense: true,
                        border: const OutlineInputBorder(),
                      ),
                      onChanged: (value) {
                        query = value;
                        setSheet(() {});
                      },
                    ),
                  ),
                  Expanded(
                    child: ListView.builder(
                      itemCount: matches.length + headerCount,
                      itemBuilder: (ctx, index) {
                        if (index == 0) {
                          return ListTile(
                            leading: const Icon(Icons.block),
                            title: const Text('—'),
                            subtitle: const Text('No value'),
                            onTap: () =>
                                Navigator.pop(ctx, const _NoneChoice()),
                          );
                        }
                        if (index == 1) {
                          return ListTile(
                            leading: const Icon(Icons.edit_outlined),
                            title: const Text('Enter manually…'),
                            onTap: () =>
                                Navigator.pop(ctx, const _ManualChoice()),
                          );
                        }
                        if (index == 2) return const Divider(height: 1);
                        if (custom && index == 3) {
                          return ListTile(
                            leading: const Icon(Icons.check, size: 20),
                            title: Text(raw, overflow: TextOverflow.ellipsis),
                            subtitle: const Text('Current value'),
                            onTap: () => Navigator.pop(ctx, raw),
                          );
                        }
                        final option = matches[index - headerCount];
                        return ListTile(
                          title:
                              Text(option, overflow: TextOverflow.ellipsis),
                          onTap: () => Navigator.pop(ctx, option),
                        );
                      },
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
    if (!mounted || result == null) return;
    if (result is _NoneChoice) {
      _setKicadValue(template, '');
    } else if (result is _ManualChoice) {
      _promptManualValue(template, symbol: symbol);
    } else if (result is String) {
      _setKicadValue(template, result);
    }
  }

  Widget _buildParameters(ThemeData theme) {
    final templates = _visibleTemplates;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Row(
          children: [
            Text('Parameters', style: theme.textTheme.titleMedium),
            const Spacer(),
            TextButton.icon(
              onPressed: _saving ? null : _addParameter,
              icon: const Icon(Icons.add),
              label: const Text('Add parameter'),
            ),
          ],
        ),
        if (_templatesError != null)
          Text('Templates unavailable: $_templatesError',
              style: theme.textTheme.bodySmall),
        if (templates.isEmpty)
          Text('No parameter values.', style: theme.textTheme.bodySmall),
        for (final template in templates) _buildParameterRow(template),
      ],
    );
  }

  Widget _buildParameterRow(ParameterTemplate template) {
    if (_isSymbolTemplate(template)) {
      return _buildKicadRow(template, symbol: true);
    }
    if (_isFootprintTemplate(template)) {
      return _buildKicadRow(template, symbol: false);
    }
    if (template.checkbox) {
      return SwitchListTile(
        dense: true,
        contentPadding: EdgeInsets.zero,
        title: Text(template.name),
        subtitle: template.units == null ? null : Text(template.units!),
        value: _paramBool[template.pk] ?? false,
        onChanged: _saving
            ? null
            : (value) => setState(() => _paramBool[template.pk] = value),
      );
    }
    if (template.choices.isNotEmpty) {
      return Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: DropdownButtonFormField<String>(
          key: ValueKey('param-${template.pk}-${_paramChoice[template.pk]}'),
          initialValue: _paramChoice[template.pk],
          isExpanded: true,
          decoration: InputDecoration(
            labelText: template.name,
            helperText: template.description,
            suffixText: template.units,
            border: const OutlineInputBorder(),
          ),
          items: [
            const DropdownMenuItem<String>(
              value: '',
              child: Text('—'),
            ),
            for (final choice in template.choices)
              DropdownMenuItem<String>(
                value: choice,
                child: Text(choice, overflow: TextOverflow.ellipsis),
              ),
          ],
          onChanged: _saving
              ? null
              : (value) => setState(() {
                    _paramChoice[template.pk] =
                        (value == null || value.isEmpty) ? null : value;
                  }),
        ),
      );
    }
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: _controllerFor(template),
        decoration: InputDecoration(
          labelText: template.name,
          helperText: template.description,
          suffixText: template.units,
          border: const OutlineInputBorder(),
        ),
      ),
    );
  }

  Widget _buildFailureBanner(ThemeData theme) {
    return Container(
      margin: const EdgeInsets.only(top: 16),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(
        color: theme.colorScheme.errorContainer,
        borderRadius: BorderRadius.circular(8),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            'Part saved, but some parameter values were not stored:',
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          const SizedBox(height: 4),
          Text(
            _paramFailures.join(', '),
            style: TextStyle(color: theme.colorScheme.onErrorContainer),
          ),
          Align(
            alignment: Alignment.centerRight,
            child: TextButton(
              onPressed: _saving ? null : _save,
              child: const Text('Retry'),
            ),
          ),
        ],
      ),
    );
  }
}

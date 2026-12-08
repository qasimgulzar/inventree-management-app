import 'dart:typed_data';

import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';

import 'add_part_screen.dart';
import 'api.dart';
import 'login_screen.dart';
import 'photo_utils.dart';
import 'server_registry.dart';
import 'servers_screen.dart';
import 'settings.dart';

class PartsScreen extends StatefulWidget {
  final AppSettings settings;
  final ServerRegistry registry;
  const PartsScreen({super.key, required this.settings, required this.registry});

  @override
  State<PartsScreen> createState() => _PartsScreenState();
}

class _PartsScreenState extends State<PartsScreen> {
  late AppSettings _settings = widget.settings;
  late PartsApi _api = PartsApi(_settings);
  final _picker = ImagePicker();
  final _search = TextEditingController();

  List<Part> _parts = [];
  bool _loading = false;
  String? _error;
  bool _onlyMissing = true;
  final Set<int> _uploading = {};

  @override
  void initState() {
    super.initState();
    _load();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  Future<void> _load() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final parts = await _api.listParts();
      parts.sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
      setState(() => _parts = parts);
    } catch (e) {
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _loading = false);
    }
  }

  List<Part> get _visible {
    final q = _search.text.trim().toLowerCase();
    return _parts.where((p) {
      if (_onlyMissing && !p.hasBlankImage) return false;
      if (q.isNotEmpty && !p.name.toLowerCase().contains(q)) return false;
      return true;
    }).toList();
  }

  Future<void> _openServers() async {
    await Navigator.of(context).push(
      MaterialPageRoute(
        builder: (_) => ServersScreen(registry: widget.registry),
      ),
    );
    if (!mounted) return;
    await _syncActiveServer();
  }

  Future<void> _switchServer(String baseUrl) async {
    if (baseUrl == widget.registry.activeUrl) return;
    await widget.registry.activate(baseUrl);
    await _syncActiveServer();
  }

  Future<void> _addServer() async {
    final added = await showAddServerFlow(context, widget.registry);
    if (!mounted || added == null) return;
    await _syncActiveServer();
  }

  /// Re-reads the registry's active server and reloads parts for it. Falls
  /// back to the login screen when no server remains.
  Future<void> _syncActiveServer() async {
    final active = widget.registry.active;
    if (active == null) {
      if (!mounted) return;
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) =>
              LoginScreen(registry: widget.registry, isFirstRun: true),
        ),
      );
      return;
    }
    setState(() {
      _settings = active.toSettings();
      _api = PartsApi(_settings);
      _parts = [];
      _error = null;
    });
    await _load();
  }

  Future<void> _openAddPart() async {
    final result = await Navigator.of(context).push<AddPartResult>(
      MaterialPageRoute(
        builder: (_) => AddPartScreen(settings: _settings, partsApi: _api),
      ),
    );
    if (result == null) return;
    setState(() {
      _parts = [
        ..._parts.where((p) => p.pk != result.part.pk),
        result.part,
      ]..sort((a, b) => a.name.toLowerCase().compareTo(b.name.toLowerCase()));
    });
    _snack('Added "${result.part.name}"');
  }

  Future<void> _chooseSource(Part part) async {
    final source = await showModalBottomSheet<ImageSource>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ListTile(
              title: Text(part.name, maxLines: 2, overflow: TextOverflow.ellipsis),
              subtitle: Text('PK ${part.pk}'),
            ),
            const Divider(height: 1),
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
    if (source != null) await _captureAndUpload(part, source);
  }

  Future<void> _captureAndUpload(Part part, ImageSource source) async {
    final XFile? shot;
    try {
      shot = await _picker.pickImage(source: source);
    } catch (e) {
      _snack('Could not open camera/gallery: $e', error: true);
      return;
    }
    if (shot == null) return;

    setState(() => _uploading.add(part.pk));
    try {
      final Uint8List? webp = await compressToWebp(shot.path);
      if (webp == null || webp.isEmpty) {
        throw ApiException('WebP conversion failed');
      }
      if (!mounted) return;
      final confirmed = await _confirmUpload(part, webp);
      if (confirmed != true) return;

      final updated = await _api.uploadImage(part.pk, webp);
      setState(() {
        final i = _parts.indexWhere((p) => p.pk == part.pk);
        if (i >= 0) _parts[i] = updated;
      });
      _snack('Uploaded "${part.name}" (${(webp.length / 1024).toStringAsFixed(0)} KB)');
    } catch (e) {
      _snack('Failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _uploading.remove(part.pk));
    }
  }

  Future<bool?> _confirmUpload(Part part, Uint8List webp) {
    return showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: Text(part.name, maxLines: 2, overflow: TextOverflow.ellipsis),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            ClipRRect(
              borderRadius: BorderRadius.circular(8),
              child: Image.memory(webp, height: 260, fit: BoxFit.contain),
            ),
            const SizedBox(height: 8),
            Text('WebP · ${(webp.length / 1024).toStringAsFixed(0)} KB'),
          ],
        ),
        actions: [
          TextButton(onPressed: () => Navigator.pop(ctx, false), child: const Text('Cancel')),
          FilledButton.icon(
            onPressed: () => Navigator.pop(ctx, true),
            icon: const Icon(Icons.cloud_upload),
            label: const Text('Upload'),
          ),
        ],
      ),
    );
  }

  void _snack(String msg, {bool error = false}) {
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(
      content: Text(msg),
      backgroundColor: error ? Colors.red.shade700 : null,
    ));
  }

  @override
  Widget build(BuildContext context) {
    final visible = _visible;
    final missingCount = _parts.where((p) => p.hasBlankImage).length;

    return Scaffold(
      appBar: AppBar(
        title: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Container(
              padding: const EdgeInsets.all(2),
              decoration: BoxDecoration(
                color: Colors.white,
                borderRadius: BorderRadius.circular(6),
              ),
              child: Image.asset('assets/inventree_logo.png', height: 24),
            ),
            const SizedBox(width: 10),
            const Text('InventreeManager'),
          ],
        ),
        actions: [
          PopupMenuButton<String>(
            tooltip: 'Servers',
            icon: const Icon(Icons.dns_outlined),
            enabled: _uploading.isEmpty,
            onSelected: (value) {
              if (value == '__add__') {
                _addServer();
              } else if (value == '__manage__') {
                _openServers();
              } else {
                _switchServer(value);
              }
            },
            itemBuilder: (ctx) {
              final activeUrl = widget.registry.activeUrl;
              return [
                for (final server in widget.registry.servers)
                  PopupMenuItem(
                    value: server.baseUrl,
                    child: Row(
                      children: [
                        Icon(
                          server.baseUrl == activeUrl
                              ? Icons.check
                              : Icons.dns_outlined,
                          size: 18,
                          color: server.baseUrl == activeUrl
                              ? Theme.of(ctx).colorScheme.primary
                              : null,
                        ),
                        const SizedBox(width: 10),
                        Flexible(
                          child: Text(
                            server.baseUrl,
                            overflow: TextOverflow.ellipsis,
                          ),
                        ),
                      ],
                    ),
                  ),
                if (widget.registry.servers.isNotEmpty)
                  const PopupMenuDivider(),
                const PopupMenuItem(
                  value: '__add__',
                  child: Row(
                    children: [
                      Icon(Icons.add, size: 18),
                      SizedBox(width: 10),
                      Text('Add server…'),
                    ],
                  ),
                ),
                const PopupMenuItem(
                  value: '__manage__',
                  child: Row(
                    children: [
                      Icon(Icons.settings_outlined, size: 18),
                      SizedBox(width: 10),
                      Text('Manage servers…'),
                    ],
                  ),
                ),
              ];
            },
          ),
          IconButton(
            tooltip: 'Reload',
            icon: const Icon(Icons.refresh),
            onPressed: _loading ? null : _load,
          ),
          IconButton(
            tooltip: 'Settings',
            icon: const Icon(Icons.settings),
            onPressed: _uploading.isEmpty ? _openServers : null,
          ),
        ],
      ),
      body: Column(
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 12, 12, 4),
            child: TextField(
              controller: _search,
              onChanged: (_) => setState(() {}),
              decoration: InputDecoration(
                hintText: 'Search products',
                prefixIcon: const Icon(Icons.search),
                isDense: true,
                border: const OutlineInputBorder(),
                suffixIcon: _search.text.isEmpty
                    ? null
                    : IconButton(
                        icon: const Icon(Icons.clear),
                        onPressed: () => setState(_search.clear),
                      ),
              ),
            ),
          ),
          SwitchListTile(
            dense: true,
            title: Text('Only without image ($missingCount of ${_parts.length})'),
            value: _onlyMissing,
            onChanged: (v) => setState(() => _onlyMissing = v),
          ),
          const Divider(height: 1),
          Expanded(child: _buildBody(visible)),
        ],
      ),
      floatingActionButton: FloatingActionButton(
        tooltip: 'Add part',
        onPressed: _openAddPart,
        child: const Icon(Icons.add),
      ),
    );
  }

  Widget _buildBody(List<Part> visible) {
    if (_loading && _parts.isEmpty) {
      return const Center(child: CircularProgressIndicator());
    }
    if (_error != null && _parts.isEmpty) {
      return Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              const Icon(Icons.error_outline, size: 48, color: Colors.red),
              const SizedBox(height: 12),
              Text(_error!, textAlign: TextAlign.center),
              const SizedBox(height: 12),
              FilledButton(onPressed: _load, child: const Text('Retry')),
            ],
          ),
        ),
      );
    }
    if (visible.isEmpty) {
      return RefreshIndicator(
        onRefresh: _load,
        child: ListView(children: const [
          SizedBox(height: 120),
          Center(child: Text('Nothing to show 🎉')),
        ]),
      );
    }
    return RefreshIndicator(
      onRefresh: _load,
      child: GridView.builder(
        padding: const EdgeInsets.all(12),
        gridDelegate: const SliverGridDelegateWithMaxCrossAxisExtent(
          maxCrossAxisExtent: 220,
          mainAxisSpacing: 12,
          crossAxisSpacing: 12,
          childAspectRatio: 0.72,
        ),
        itemCount: visible.length,
        itemBuilder: (_, i) => _PartTile(
          part: visible[i],
          api: _api,
          uploading: _uploading.contains(visible[i].pk),
          onCapture: () => _chooseSource(visible[i]),
        ),
      ),
    );
  }
}

class _PartTile extends StatelessWidget {
  final Part part;
  final PartsApi api;
  final bool uploading;
  final VoidCallback onCapture;

  const _PartTile({
    required this.part,
    required this.api,
    required this.uploading,
    required this.onCapture,
  });

  @override
  Widget build(BuildContext context) {
    final thumb = part.thumbnail;
    return Card(
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: uploading ? null : onCapture,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  Container(
                    color: Colors.grey.shade100,
                    child: thumb == null || thumb.isEmpty
                        ? const Icon(Icons.image_not_supported, size: 40)
                        : Image.network(
                            api.resolveUrl(thumb),
                            headers: api.authHeaders,
                            fit: BoxFit.contain,
                            errorBuilder: (_, __, ___) =>
                                const Icon(Icons.broken_image, size: 40),
                          ),
                  ),
                  if (uploading)
                    Container(
                      color: Colors.black45,
                      child: const Center(
                          child: CircularProgressIndicator(color: Colors.white)),
                    ),
                  if (!part.hasBlankImage)
                    const Positioned(
                      top: 6, right: 6,
                      child: Icon(Icons.check_circle, color: Colors.green),
                    ),
                  Positioned(
                    left: 6,
                    bottom: 6,
                    child: _StockBadge(part: part),
                  ),
                ],
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(8, 8, 8, 4),
              child: Text(
                part.name,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: Theme.of(context).textTheme.bodyMedium,
              ),
            ),
            Padding(
              padding: const EdgeInsets.fromLTRB(4, 0, 4, 4),
              child: TextButton.icon(
                onPressed: uploading ? null : onCapture,
                icon: Icon(part.hasBlankImage ? Icons.add_a_photo : Icons.photo_camera),
                label: Text(part.hasBlankImage ? 'Add photo' : 'Replace'),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _StockBadge extends StatelessWidget {
  final Part part;

  const _StockBadge({required this.part});

  @override
  Widget build(BuildContext context) {
    final positive = part.inStock > 0;
    final color = positive ? Colors.green.shade700 : Colors.red.shade700;
    final textColor = positive ? Colors.green.shade800 : Colors.red.shade800;
    final items = part.stockItemCount;
    return Tooltip(
      message: '$items stock item${items == 1 ? '' : 's'}',
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 3),
        decoration: BoxDecoration(
          color: const Color(0xE6FFFFFF),
          borderRadius: BorderRadius.circular(6),
          border: Border.all(color: Colors.black12),
        ),
        child: Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Icon(Icons.inventory_2_outlined, size: 13, color: color),
            const SizedBox(width: 4),
            Text(
              part.stockLabel,
              style: TextStyle(
                fontSize: 11,
                height: 1.1,
                fontWeight: FontWeight.w600,
                color: textColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

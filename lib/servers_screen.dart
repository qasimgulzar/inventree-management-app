import 'package:flutter/material.dart';

import 'api.dart';
import 'login_screen.dart';
import 'server_registry.dart';
import 'settings.dart';

enum _AddServerMode { signIn, token }

/// Asks whether to add a server by signing in or by pasting an API token,
/// then runs that flow. Returns the added server's settings (already saved and
/// activated), or null when cancelled.
Future<AppSettings?> showAddServerFlow(
  BuildContext context,
  ServerRegistry registry,
) async {
  final mode = await showModalBottomSheet<_AddServerMode>(
    context: context,
    builder: (ctx) => SafeArea(
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          ListTile(
            leading: const Icon(Icons.person),
            title: const Text('Sign in with username & password'),
            onTap: () => Navigator.pop(ctx, _AddServerMode.signIn),
          ),
          ListTile(
            leading: const Icon(Icons.key),
            title: const Text('Enter an API token'),
            onTap: () => Navigator.pop(ctx, _AddServerMode.token),
          ),
        ],
      ),
    ),
  );
  if (mode == null || !context.mounted) return null;
  if (mode == _AddServerMode.signIn) {
    return Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(builder: (_) => LoginScreen(registry: registry)),
    );
  }
  return Navigator.of(context).push<AppSettings>(
    MaterialPageRoute(
      builder: (_) => ServerFormScreen(registry: registry, isAdding: true),
    ),
  );
}

/// Lists saved servers and lets the user switch, add, edit, or remove them.
class ServersScreen extends StatefulWidget {
  final ServerRegistry registry;

  const ServersScreen({super.key, required this.registry});

  @override
  State<ServersScreen> createState() => _ServersScreenState();
}

class _ServersScreenState extends State<ServersScreen> {
  ServerRegistry get _registry => widget.registry;

  Future<void> _switchTo(SavedServer server) async {
    await _registry.activate(server.baseUrl);
    if (!mounted) return;
    Navigator.of(context).pop();
  }

  Future<void> _addServer() async {
    final added = await showAddServerFlow(context, _registry);
    if (!mounted || added == null) return;
    // Adding activates the new server, so return to the parts list.
    Navigator.of(context).pop();
  }

  Future<void> _editServer(SavedServer server) async {
    final updated = await Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(
        builder: (_) => ServerFormScreen(
          registry: _registry,
          initial: server.toSettings(),
        ),
      ),
    );
    if (!mounted || updated == null) return;
    setState(() {});
  }

  Future<void> _signInAgain(SavedServer server) async {
    final updated = await Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          registry: _registry,
          initialUrl: server.baseUrl,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    Navigator.of(context).pop();
  }

  Future<void> _removeServer(SavedServer server) async {
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (ctx) => AlertDialog(
        title: const Text('Remove server?'),
        content: Text(
          '${server.baseUrl}\n\nThe address stays in the login suggestions; '
          'its API token will be deleted.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(ctx, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(ctx, true),
            child: const Text('Remove'),
          ),
        ],
      ),
    );
    if (!mounted || confirmed != true) return;
    await _registry.remove(server.baseUrl);
    if (!mounted) return;
    if (_registry.isEmpty) {
      Navigator.of(context).pop();
      return;
    }
    setState(() {});
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      appBar: AppBar(title: const Text('Servers')),
      body: ListView(
        padding: const EdgeInsets.all(16),
        children: [
          if (_registry.servers.isEmpty)
            Text('No servers saved.', style: theme.textTheme.bodyMedium),
          for (final server in _registry.servers)
            Card(
              margin: const EdgeInsets.only(bottom: 8),
              child: ListTile(
                leading: Icon(
                  server.baseUrl == _registry.activeUrl
                      ? Icons.check_circle
                      : Icons.dns_outlined,
                  color: server.baseUrl == _registry.activeUrl
                      ? theme.colorScheme.primary
                      : null,
                ),
                title: Text(server.baseUrl, overflow: TextOverflow.ellipsis),
                subtitle: Text(
                  server.baseUrl == _registry.activeUrl
                      ? 'Active · API token stored'
                      : 'API token stored',
                ),
                onTap: () => _switchTo(server),
                trailing: PopupMenuButton<String>(
                  tooltip: 'Server actions',
                  onSelected: (action) {
                    if (action == 'edit') {
                      _editServer(server);
                    } else if (action == 'signin') {
                      _signInAgain(server);
                    } else if (action == 'remove') {
                      _removeServer(server);
                    }
                  },
                  itemBuilder: (ctx) => const [
                    PopupMenuItem(value: 'edit', child: Text('Edit')),
                    PopupMenuItem(
                        value: 'signin',
                        child: Text('Sign in again')),
                    PopupMenuItem(value: 'remove', child: Text('Remove')),
                  ],
                ),
              ),
            ),
          const SizedBox(height: 8),
          FilledButton.icon(
            onPressed: _addServer,
            icon: const Icon(Icons.add),
            label: const Text('Add server'),
          ),
          const SizedBox(height: 16),
          Text(
            'Only server addresses and API tokens are stored. Usernames and '
            'passwords are never saved.',
            style: theme.textTheme.bodySmall,
          ),
        ],
      ),
    );
  }
}

/// Adds or edits one server: address + API token.
class ServerFormScreen extends StatefulWidget {
  final ServerRegistry registry;
  final AppSettings? initial;
  final bool isAdding;

  const ServerFormScreen({
    super.key,
    required this.registry,
    this.initial,
    this.isAdding = false,
  });

  @override
  State<ServerFormScreen> createState() => _ServerFormScreenState();
}

class _ServerFormScreenState extends State<ServerFormScreen> {
  late final TextEditingController _url =
      TextEditingController(text: widget.initial?.baseUrl ?? '');
  late final TextEditingController _token =
      TextEditingController(text: widget.initial?.token ?? '');
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  bool _showToken = false;

  @override
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  AppSettings get _current => AppSettings(
        baseUrl: AppSettings.normalizeBaseUrl(_url.text),
        token: AppSettings.normalizeToken(_token.text),
      );

  Future<bool> _testConnection() async {
    try {
      final parts = await PartsApi(_current).listParts();
      final missing = parts.where((p) => p.hasBlankImage).length;
      _snack('Connected: ${parts.length} products, $missing without image.');
      return true;
    } catch (e) {
      _snack('Connection failed: $e', error: true);
      return false;
    }
  }

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    await _testConnection();
    if (mounted) setState(() => _busy = false);
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      if (widget.isAdding && !await _testConnection()) return;
      final settings = _current;
      await widget.registry.upsert(
        SavedServer(baseUrl: settings.baseUrl, token: settings.token),
      );
      if (widget.isAdding ||
          widget.registry.activeUrl == settings.baseUrl) {
        await widget.registry.activate(settings.baseUrl);
      }
      if (!mounted) return;
      Navigator.of(context).pop(settings);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _signIn() async {
    final updated = await Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(
        builder: (_) => LoginScreen(
          registry: widget.registry,
          initialUrl: AppSettings.normalizeBaseUrl(_url.text),
        ),
      ),
    );
    if (!mounted || updated == null) return;
    Navigator.of(context).pop(updated);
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
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isAdding ? 'Add server' : 'Edit server'),
      ),
      body: Form(
        key: _formKey,
        child: ListView(
          padding: const EdgeInsets.all(16),
          children: [
            TextFormField(
              controller: _url,
              keyboardType: TextInputType.url,
              autocorrect: false,
              decoration: const InputDecoration(
                labelText: 'Base URL',
                hintText: 'https://inventory.example.com',
                border: OutlineInputBorder(),
                prefixIcon: Icon(Icons.link),
              ),
              validator: (v) {
                final s = AppSettings.normalizeBaseUrl(v ?? '');
                final u = Uri.tryParse(s);
                if (s.isEmpty) return 'Required';
                if (u == null ||
                    !(u.scheme == 'http' || u.scheme == 'https') ||
                    u.host.isEmpty) {
                  return 'Must start with http:// or https://';
                }
                return null;
              },
            ),
            const SizedBox(height: 16),
            TextFormField(
              controller: _token,
              obscureText: !_showToken,
              autocorrect: false,
              enableSuggestions: false,
              decoration: InputDecoration(
                labelText: 'Auth Token',
                helperText:
                    'Paste the token (with or without the "Token " prefix)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.key),
                suffixIcon: IconButton(
                  icon: Icon(
                      _showToken ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showToken = !_showToken),
                ),
              ),
              validator: (v) =>
                  AppSettings.normalizeToken(v ?? '').isEmpty
                      ? 'Required'
                      : null,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _test,
                    icon: _busy
                        ? const SizedBox(
                            width: 16,
                            height: 16,
                            child: CircularProgressIndicator(strokeWidth: 2))
                        : const Icon(Icons.wifi_tethering),
                    label: const Text('Test'),
                  ),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: FilledButton.icon(
                    onPressed: _busy ? null : _save,
                    icon: const Icon(Icons.save),
                    label: Text(widget.isAdding ? 'Connect' : 'Save'),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              onPressed: _busy ? null : _signIn,
              icon: const Icon(Icons.person),
              label: const Text('Sign in with username & password'),
            ),
          ],
        ),
      ),
    );
  }
}

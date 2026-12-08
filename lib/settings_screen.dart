import 'package:flutter/material.dart';

import 'api.dart';
import 'login_screen.dart';
import 'parts_screen.dart';
import 'settings.dart';

class SettingsScreen extends StatefulWidget {
  final AppSettings initial;
  final bool isFirstRun;

  const SettingsScreen({super.key, required this.initial, this.isFirstRun = false});

  @override
  State<SettingsScreen> createState() => _SettingsScreenState();
}

class _SettingsScreenState extends State<SettingsScreen> {
  late final TextEditingController _url =
      TextEditingController(text: widget.initial.baseUrl);
  late final TextEditingController _token =
      TextEditingController(text: widget.initial.token);
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  bool _showToken = false;

  AppSettings get _current => AppSettings(
        baseUrl: AppSettings.normalizeBaseUrl(_url.text),
        token: AppSettings.normalizeToken(_token.text),
        username: widget.initial.username,
      );

  Future<void> _test() async {
    if (!_formKey.currentState!.validate()) return;
    setState(() => _busy = true);
    try {
      final parts = await PartsApi(_current).listParts();
      final missing = parts.where((p) => p.hasBlankImage).length;
      _snack('Connected: ${parts.length} products, $missing without image.');
    } catch (e) {
      _snack('Connection failed: $e', error: true);
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _save() async {
    if (!_formKey.currentState!.validate()) return;
    final s = _current;
    await s.save();
    if (!mounted) return;
    if (widget.isFirstRun) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(builder: (_) => PartsScreen(settings: s)),
      );
    } else {
      Navigator.of(context).pop(s);
    }
  }

  Future<void> _signIn() async {
    final updated = await Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(builder: (_) => LoginScreen(initial: _current)),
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
  void dispose() {
    _url.dispose();
    _token.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(title: const Text('Settings')),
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
                if (u == null || !(u.scheme == 'http' || u.scheme == 'https') || u.host.isEmpty) {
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
                helperText: 'Paste the token (with or without the "Token " prefix)',
                border: const OutlineInputBorder(),
                prefixIcon: const Icon(Icons.key),
                suffixIcon: IconButton(
                  icon: Icon(_showToken ? Icons.visibility_off : Icons.visibility),
                  onPressed: () => setState(() => _showToken = !_showToken),
                ),
              ),
              validator: (v) =>
                  AppSettings.normalizeToken(v ?? '').isEmpty ? 'Required' : null,
            ),
            const SizedBox(height: 24),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: _busy ? null : _test,
                    icon: _busy
                        ? const SizedBox(
                            width: 16, height: 16,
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
                    label: const Text('Save'),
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

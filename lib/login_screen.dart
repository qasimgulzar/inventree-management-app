import 'package:flutter/material.dart';

import 'api.dart';
import 'parts_screen.dart';
import 'server_registry.dart';
import 'servers_screen.dart';
import 'settings.dart';

/// InvenTree-branded sign-in screen using username + password.
class LoginScreen extends StatefulWidget {
  final ServerRegistry registry;
  final String initialUrl;
  final bool isFirstRun;

  const LoginScreen({
    super.key,
    required this.registry,
    this.initialUrl = '',
    this.isFirstRun = false,
  });

  @override
  State<LoginScreen> createState() => _LoginScreenState();
}

class _LoginScreenState extends State<LoginScreen> {
  late final TextEditingController _url =
      TextEditingController(text: widget.initialUrl);
  final _username = TextEditingController();
  final _password = TextEditingController();
  final _formKey = GlobalKey<FormState>();
  bool _busy = false;
  bool _showPassword = false;
  String? _error;

  @override
  void dispose() {
    _url.dispose();
    _username.dispose();
    _password.dispose();
    super.dispose();
  }

  Future<void> _signIn() async {
    if (!_formKey.currentState!.validate()) return;
    FocusScope.of(context).unfocus();
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final baseUrl = AppSettings.normalizeBaseUrl(_url.text);
      final username = _username.text.trim();
      final token = await AuthApi.login(
        baseUrl: baseUrl,
        username: username,
        password: _password.text,
      );
      final settings = AppSettings(baseUrl: baseUrl, token: token);
      await widget.registry.upsert(
        SavedServer(baseUrl: baseUrl, token: token),
      );
      await widget.registry.activate(baseUrl);
      if (!mounted) return;
      _done(settings);
    } catch (e) {
      if (!mounted) return;
      setState(() => _error = e.toString());
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  void _done(AppSettings settings) {
    if (widget.isFirstRun) {
      Navigator.of(context).pushReplacement(
        MaterialPageRoute(
          builder: (_) => PartsScreen(
            settings: settings,
            registry: widget.registry,
          ),
        ),
      );
    } else {
      Navigator.of(context).pop(settings);
    }
  }

  Future<void> _useTokenInstead() async {
    final updated = await Navigator.of(context).push<AppSettings>(
      MaterialPageRoute(
        builder: (_) => ServerFormScreen(
          registry: widget.registry,
          initial: AppSettings(
            baseUrl: AppSettings.normalizeBaseUrl(_url.text),
            token: '',
          ),
          isAdding: true,
        ),
      ),
    );
    if (!mounted || updated == null) return;
    _done(updated);
  }

  Future<void> _pickSavedHost() async {
    final hosts = widget.registry.knownHosts;
    if (hosts.isEmpty) return;
    final picked = await showModalBottomSheet<String>(
      context: context,
      builder: (ctx) => SafeArea(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            const Padding(
              padding: EdgeInsets.fromLTRB(16, 16, 16, 8),
              child: Align(
                alignment: Alignment.centerLeft,
                child: Text('Saved servers'),
              ),
            ),
            for (final host in hosts)
              ListTile(
                leading: const Icon(Icons.dns_outlined),
                title: Text(host),
                onTap: () => Navigator.pop(ctx, host),
              ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
    if (!mounted || picked == null) return;
    setState(() => _url.text = picked);
  }

  @override
  Widget build(BuildContext context) {
    final theme = Theme.of(context);
    return Scaffold(
      body: SafeArea(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: Form(
                key: _formKey,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Center(
                      child: Image.asset('assets/inventree_logo.png', height: 132),
                    ),
                    const SizedBox(height: 16),
                    Text(
                      'InventreeManager',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.headlineMedium
                          ?.copyWith(fontWeight: FontWeight.w700),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      'Sign in to InvenTree',
                      textAlign: TextAlign.center,
                      style: theme.textTheme.bodyMedium
                          ?.copyWith(color: theme.colorScheme.onSurfaceVariant),
                    ),
                    const SizedBox(height: 28),
                    TextFormField(
                      controller: _url,
                      keyboardType: TextInputType.url,
                      autocorrect: false,
                      textInputAction: TextInputAction.next,
                      decoration: InputDecoration(
                        labelText: 'Base URL',
                        hintText: 'https://inventory.example.com',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.link),
                        suffixIcon: widget.registry.knownHosts.isEmpty
                            ? null
                            : IconButton(
                                tooltip: 'Saved servers',
                                icon: const Icon(Icons.dns_outlined),
                                onPressed: _busy ? null : _pickSavedHost,
                              ),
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
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _username,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.next,
                      decoration: const InputDecoration(
                        labelText: 'Username',
                        border: OutlineInputBorder(),
                        prefixIcon: Icon(Icons.person_outline),
                      ),
                      validator: (v) =>
                          (v ?? '').trim().isEmpty ? 'Required' : null,
                    ),
                    const SizedBox(height: 12),
                    TextFormField(
                      controller: _password,
                      obscureText: !_showPassword,
                      autocorrect: false,
                      enableSuggestions: false,
                      textInputAction: TextInputAction.done,
                      onFieldSubmitted: (_) => _busy ? null : _signIn(),
                      decoration: InputDecoration(
                        labelText: 'Password',
                        border: const OutlineInputBorder(),
                        prefixIcon: const Icon(Icons.lock_outline),
                        suffixIcon: IconButton(
                          icon: Icon(_showPassword
                              ? Icons.visibility_off
                              : Icons.visibility),
                          onPressed: () =>
                              setState(() => _showPassword = !_showPassword),
                        ),
                      ),
                      validator: (v) =>
                          (v ?? '').isEmpty ? 'Required' : null,
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 16),
                      Container(
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(
                          color: theme.colorScheme.errorContainer,
                          borderRadius: BorderRadius.circular(8),
                        ),
                        child: Row(
                          children: [
                            Icon(Icons.error_outline,
                                size: 20,
                                color: theme.colorScheme.onErrorContainer),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                _error!,
                                style: TextStyle(
                                    color: theme.colorScheme.onErrorContainer),
                              ),
                            ),
                          ],
                        ),
                      ),
                    ],
                    const SizedBox(height: 20),
                    FilledButton.icon(
                      onPressed: _busy ? null : _signIn,
                      style: FilledButton.styleFrom(
                        minimumSize: const Size.fromHeight(48),
                      ),
                      icon: _busy
                          ? const SizedBox(
                              width: 18,
                              height: 18,
                              child: CircularProgressIndicator(
                                  strokeWidth: 2, color: Colors.white),
                            )
                          : const Icon(Icons.login),
                      label: Text(_busy ? 'Signing in…' : 'Sign in'),
                    ),
                    const SizedBox(height: 8),
                    TextButton(
                      onPressed: _busy ? null : _useTokenInstead,
                      child: const Text('Use an API token instead'),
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

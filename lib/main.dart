import 'package:flutter/material.dart';

import 'login_screen.dart';
import 'parts_screen.dart';
import 'server_registry.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const InventreeManagerApp());
}

class InventreeManagerApp extends StatelessWidget {
  const InventreeManagerApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'InventreeManager',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const _StartGate(),
    );
  }
}

/// Opens Login when no server is saved, otherwise the active server's parts.
class _StartGate extends StatelessWidget {
  const _StartGate();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<ServerRegistry>(
      future: ServerRegistry.load(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        final registry = snap.data!;
        final active = registry.active;
        return active != null
            ? PartsScreen(settings: active.toSettings(), registry: registry)
            : LoginScreen(registry: registry, isFirstRun: true);
      },
    );
  }
}

import 'package:flutter/material.dart';

import 'login_screen.dart';
import 'parts_screen.dart';
import 'settings.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const PhotoSyncApp());
}

class PhotoSyncApp extends StatelessWidget {
  const PhotoSyncApp({super.key});

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: 'PhotoSync',
      debugShowCheckedModeBanner: false,
      theme: buildAppTheme(),
      home: const _StartGate(),
    );
  }
}

/// Opens Login on first launch, otherwise the parts list.
class _StartGate extends StatelessWidget {
  const _StartGate();

  @override
  Widget build(BuildContext context) {
    return FutureBuilder<AppSettings>(
      future: AppSettings.load(),
      builder: (context, snap) {
        if (!snap.hasData) {
          return const Scaffold(
              body: Center(child: CircularProgressIndicator()));
        }
        final s = snap.data!;
        return s.isConfigured
            ? PartsScreen(settings: s)
            : LoginScreen(initial: s, isFirstRun: true);
      },
    );
  }
}

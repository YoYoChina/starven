import 'package:flutter/material.dart';
import 'main_shell.dart';
import 'login_page.dart';
import 'state.dart';
import 'theme.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StarvenApp());
}

class StarvenApp extends StatefulWidget {
  const StarvenApp({super.key});

  @override
  State<StarvenApp> createState() => _StarvenAppState();
}

class _StarvenAppState extends State<StarvenApp> {
  final AppState _state = AppState();

  @override
  void initState() {
    super.initState();
    _state.restore();
  }

  @override
  Widget build(BuildContext context) {
    return MaterialApp(
      title: '星湾',
      debugShowCheckedModeBanner: false,
      theme: buildTheme(),
      home: AnimatedBuilder(
        animation: _state,
        builder: (_, __) {
          if (!_state.ready) {
            return const Scaffold(
              body: Center(child: CircularProgressIndicator()),
            );
          }
          return _state.loggedIn
              ? MainShell(state: _state)
              : LoginPage(state: _state);
        },
      ),
    );
  }
}

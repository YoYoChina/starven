import 'package:flutter/material.dart';
import 'main_shell.dart';
import 'login_page.dart';
import 'state.dart';
import 'theme.dart';
import 'brand.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  runApp(const StarvenApp());
}

class StarvenApp extends StatefulWidget {
  const StarvenApp({super.key});

  @override
  State<StarvenApp> createState() => _StarvenAppState();
}

class _StarvenAppState extends State<StarvenApp> with WidgetsBindingObserver {
  final AppState _state = AppState();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addObserver(this);
    _state.restore();
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 修复「切出去再回来就一直连不上，必须杀掉重进」
    if (state == AppLifecycleState.resumed) _state.onResumed();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _state,
      builder: (context, _) {
        return MaterialApp(
          title: kBrandName,
          debugShowCheckedModeBanner: false,
          theme: buildTheme(), // 主色由 SColors.applyAccent 全局注入
          builder: (context, child) => MediaQuery(
            data: MediaQuery.of(context).copyWith(
              textScaler: TextScaler.linear(_state.uiScale),
            ),
            child: child ?? const SizedBox.shrink(),
          ),
          home: !_state.ready
              ? const Scaffold(
                  body: Center(child: CircularProgressIndicator()),
                )
              : _state.loggedIn
                  ? MainShell(state: _state)
                  : LoginPage(state: _state),
        );
      },
    );
  }
}

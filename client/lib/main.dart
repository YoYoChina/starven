import 'package:flutter/material.dart';
import 'main_shell.dart';
import 'login_page.dart';
import 'state.dart';
import 'theme.dart';
import 'brand.dart';
import 'notifications.dart';
import 'permissions.dart';

void main() {
  WidgetsFlutterBinding.ensureInitialized();
  AppNotifications.init();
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
    _state.socket.stream.listen(_onFrame);
  }

  /// 收到消息帧：App 在后台时弹系统通知（前台由聊天页自己处理）。
  void _onFrame(Map<String, dynamic> frame) {
    if (frame['t'] != 'msg') return;
    if (_state.loggedIn && _state.userId != null &&
        frame['sender']?.toString() == _state.userId?.toString()) {
      return; // 自己发的（含多端回声）不通知
    }
    final convId = frame['conv_id']?.toString();
    if (convId != null && convId == AppNotifications.activeConvId) return;
    final title = frame['sender_name']?.toString();
    AppNotifications.showMessage(
      title: (title == null || title.isEmpty) ? '新消息' : title,
      body: AppNotifications.summarize(frame),
      convId: convId,
    );
  }

  @override
  void dispose() {
    WidgetsBinding.instance.removeObserver(this);
    super.dispose();
  }

  @override
  void didChangeAppLifecycleState(AppLifecycleState state) {
    // 修复「切出去再回来就一直连不上，必须杀掉重进」
    if (state == AppLifecycleState.resumed) {
      _state.onResumed();
      AppPermissions.requestAll();
    }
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

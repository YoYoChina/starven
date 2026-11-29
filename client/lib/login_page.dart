import 'package:flutter/material.dart';
import 'api.dart';
import 'glass.dart';
import 'state.dart';
import 'theme.dart';
import 'brand.dart';
import 'scale.dart';

class LoginPage extends StatefulWidget {
  final AppState state;
  const LoginPage({super.key, required this.state});

  @override
  State<LoginPage> createState() => _LoginPageState();
}

class _LoginPageState extends State<LoginPage> {
  final _account = TextEditingController();
  final _password = TextEditingController();
  final _nickname = TextEditingController();
  final _customId = TextEditingController();
  bool _register = false;
  bool _busy = false;
  String? _error;

  Future<void> _submit() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final data = _register
          ? await widget.state.api.post('/auth/register', {
              'nickname': _nickname.text.trim(),
              'password': _password.text,
              if (_customId.text.trim().isNotEmpty)
                'starven_id': _customId.text.trim().toUpperCase(),
            })
          : await widget.state.api.post('/auth/login', {
              'account': _account.text.trim(),
              'password': _password.text,
            });
      await widget.state.applyLogin(data as Map<String, dynamic>);
    } on ApiException catch (e) {
      // 服务器真的回了业务错误（如流星号被占用），原样显示
      if (mounted) setState(() => _error = e.message);
    } on NetException catch (e) {
      if (mounted) setState(() => _error = e.message);
    } catch (e) {
      // 以前这里一律显示「连不上服务器」，把「本地保存登录态失败」
      // 也伪装成网络问题，害得人反复重进 App。现在说人话。
      if (mounted) setState(() => _error = '本机保存登录态时出错：$e');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return Scaffold(
      body: GlassBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: EdgeInsets.all(sc(24, k)),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: GlassBox(
                padding: EdgeInsets.all(sc(22, k)),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    BrushTitle(text: kBrandName, scale: k),
                    SizedBox(height: sc(10, k)),
                    Text(
                      kBrandSlogan,
                      textAlign: TextAlign.center,
                      style: TextStyle(
                          fontSize: sc(11.5, k), color: SColors.muted),
                    ),
                    SizedBox(height: sc(26, k)),
                    if (!_register)
                      TextField(
                        controller: _account,
                        decoration: InputDecoration(
                          hintText: '流星号 或 昵称',
                          prefixIcon: Icon(Icons.alternate_email,
                              size: sc(19, k)),
                        ),
                      ),
                    if (!_register) SizedBox(height: sc(12, k)),
                    if (_register)
                      TextField(
                        controller: _nickname,
                        decoration: InputDecoration(
                          hintText: '昵称（可随时改）',
                          prefixIcon: Icon(Icons.person_outline,
                              size: sc(19, k)),
                        ),
                      ),
                    if (_register) SizedBox(height: sc(12, k)),
                    if (_register)
                      TextField(
                        controller: _customId,
                        decoration: InputDecoration(
                          hintText: '自定义流星号（选填，如 SV-7K2M9Q）',
                          prefixIcon: Icon(Icons.tag, size: sc(19, k)),
                        ),
                      ),
                    if (_register) SizedBox(height: sc(12, k)),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _busy ? null : _submit(),
                      decoration: InputDecoration(
                        hintText: '密码',
                        prefixIcon:
                            Icon(Icons.lock_outline, size: sc(19, k)),
                      ),
                    ),
                    if (_error != null) ...[
                      SizedBox(height: sc(12, k)),
                      Text(_error!,
                          style: TextStyle(
                              color: SColors.danger,
                              fontSize: sc(12.5, k))),
                    ],
                    SizedBox(height: sc(20, k)),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: SColors.gold,
                        foregroundColor: SColors.bg,
                        padding: EdgeInsets.symmetric(
                            vertical: sc(13, k)),
                        shape: RoundedRectangleBorder(
                            borderRadius:
                                BorderRadius.circular(sc(14, k))),
                      ),
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? SizedBox(
                              height: sc(17, k),
                              width: sc(17, k),
                              child: const CircularProgressIndicator(
                                  strokeWidth: 2))
                          : Text(_register ? '注册并加入' : '进入流星',
                              style: TextStyle(
                                  fontSize: sc(14, k),
                                  fontWeight: FontWeight.w700)),
                    ),
                    SizedBox(height: sc(6, k)),
                    TextButton(
                      onPressed: () =>
                          setState(() => _register = !_register),
                      child: Text(
                        _register ? '已有流星号，去登录' : '还没有账号？注册一个',
                        style: TextStyle(
                            color: SColors.muted, fontSize: sc(12.5, k)),
                      ),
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

import 'package:flutter/material.dart';
import 'api.dart';
import 'glass.dart';
import 'state.dart';
import 'theme.dart';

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
      setState(() => _error = e.message);
    } catch (e) {
      setState(() => _error = '连不上服务器，请检查网络或稍后再试');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      body: GlassBackground(
        child: Center(
          child: SingleChildScrollView(
            padding: const EdgeInsets.all(24),
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 420),
              child: GlassBox(
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    const Text(
                      '星 湾',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        fontSize: 34,
                        fontWeight: FontWeight.w700,
                        letterSpacing: 10,
                        color: SColors.gold,
                      ),
                    ),
                    const SizedBox(height: 8),
                    const Text(
                      '我们不止是工作，更是同频伙伴的聚集地',
                      textAlign: TextAlign.center,
                      style: TextStyle(fontSize: 12, color: SColors.muted),
                    ),
                    const SizedBox(height: 28),
                    if (!_register)
                      TextField(
                        controller: _account,
                        decoration: const InputDecoration(
                          hintText: '流星号 或 昵称',
                          prefixIcon: Icon(Icons.alternate_email, size: 20),
                        ),
                      ),
                    if (!_register) const SizedBox(height: 14),
                    if (_register)
                      TextField(
                        controller: _nickname,
                        decoration: const InputDecoration(
                          hintText: '昵称（可随时改）',
                          prefixIcon: Icon(Icons.person_outline, size: 20),
                        ),
                      ),
                    if (_register) const SizedBox(height: 14),
                    if (_register)
                      TextField(
                        controller: _customId,
                        decoration: const InputDecoration(
                          hintText: '自定义流星号（选填，如 SV-7K2M9Q）',
                          prefixIcon: Icon(Icons.tag, size: 20),
                        ),
                      ),
                    if (_register) const SizedBox(height: 14),
                    TextField(
                      controller: _password,
                      obscureText: true,
                      onSubmitted: (_) => _busy ? null : _submit(),
                      decoration: const InputDecoration(
                        hintText: '密码',
                        prefixIcon: Icon(Icons.lock_outline, size: 20),
                      ),
                    ),
                    if (_error != null) ...[
                      const SizedBox(height: 14),
                      Text(_error!,
                          style: const TextStyle(
                              color: SColors.danger, fontSize: 13)),
                    ],
                    const SizedBox(height: 22),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: SColors.gold,
                        foregroundColor: SColors.bg,
                        padding: const EdgeInsets.symmetric(vertical: 15),
                        shape: RoundedRectangleBorder(
                            borderRadius: BorderRadius.circular(14)),
                      ),
                      onPressed: _busy ? null : _submit,
                      child: _busy
                          ? const SizedBox(
                              height: 18,
                              width: 18,
                              child: CircularProgressIndicator(strokeWidth: 2))
                          : Text(_register ? '注册并加入' : '进入星湾',
                              style: const TextStyle(
                                  fontSize: 15, fontWeight: FontWeight.w700)),
                    ),
                    const SizedBox(height: 10),
                    TextButton(
                      onPressed: () =>
                          setState(() => _register = !_register),
                      child: Text(
                        _register ? '已有流星号，去登录' : '还没有账号？注册一个',
                        style: const TextStyle(
                            color: SColors.muted, fontSize: 13),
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

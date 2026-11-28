import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';

class ProfilePage extends StatefulWidget {
  final AppState state;
  const ProfilePage({super.key, required this.state});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _notifyOn = true;
  final _nameCtrl = TextEditingController();
  final _aiBase = TextEditingController();
  final _aiKey = TextEditingController();
  final _aiModel = TextEditingController();

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.state.nickname ?? '';
    _aiBase.text = widget.state.aiBaseUrl ?? '';
    _aiKey.text = widget.state.aiKey ?? '';
    _aiModel.text = widget.state.aiModel ?? '';
    _loadNotify();
  }

  Future<void> _loadNotify() async {
    try {
      final r = await widget.state.api.get('/me/notify') as Map<String, dynamic>;
      if (mounted) setState(() => _notifyOn = r['same_enabled'] != false);
    } on ApiException catch (_) {}
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _aiBase.dispose();
    _aiKey.dispose();
    _aiModel.dispose();
    super.dispose();
  }

  void _toast(String s) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    return ListView(
      padding: const EdgeInsets.fromLTRB(18, 24, 18, 120),
      children: [
        const Text('我',
            style: TextStyle(
                fontSize: 26,
                fontWeight: FontWeight.w700,
                color: SColors.gold)),
        const SizedBox(height: 20),
        GlassBox(
          child: Row(
            children: [
              CircleAvatar(
                radius: 30,
                backgroundColor: SColors.gold.withValues(alpha: 0.2),
                child: const Icon(Icons.person,
                    size: 30, color: SColors.gold),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.nickname ?? '伙伴',
                        style: const TextStyle(
                            fontSize: 19, fontWeight: FontWeight.w700)),
                    const SizedBox(height: 5),
                    GestureDetector(
                      onTap: () {
                        Clipboard.setData(
                            ClipboardData(text: s.starvenId ?? ''));
                        _toast('流星号已复制');
                      },
                      child: Text(s.starvenId ?? '',
                          style: const TextStyle(
                              fontSize: 13, color: SColors.gold)),
                    ),
                  ],
                ),
              ),
              const Icon(Icons.copy, size: 16, color: SColors.muted),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('昵称',
                  style: TextStyle(fontSize: 13, color: SColors.muted)),
              const SizedBox(height: 10),
              Row(
                children: [
                  Expanded(
                      child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(hintText: '改个名字'),
                  )),
                  const SizedBox(width: 10),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: SColors.gold,
                        foregroundColor: SColors.bg),
                    onPressed: () async {
                      try {
                        await s.api.patch('/me',
                            {'nickname': _nameCtrl.text.trim()});
                        await s.setProfile(name: _nameCtrl.text.trim());
                        _toast('已更新');
                      } on ApiException catch (e) {
                        _toast(e.message);
                      }
                    },
                    child: const Text('保存'),
                  ),
                ],
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassBox(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _notifyOn,
            activeColor: SColors.gold,
            title: const Text('有人和你同频时提醒我',
                style: TextStyle(fontSize: 14)),
            subtitle: const Text('每天最多 2 条，不轰炸',
                style: TextStyle(fontSize: 11, color: SColors.muted)),
            onChanged: (v) async {
              setState(() => _notifyOn = v);
              try {
                await s.api.patch('/me/notify', {'same_enabled': v});
              } on ApiException catch (e) {
                _toast(e.message);
              }
            },
          ),
        ),
        const SizedBox(height: 16),
        GlassBox(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('接入自己的 AI（BYOK）',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              const SizedBox(height: 6),
              const Text('密钥只存在本机，不上传服务器',
                  style: TextStyle(fontSize: 11, color: SColors.muted)),
              const SizedBox(height: 14),
              TextField(
                  controller: _aiBase,
                  decoration:
                      const InputDecoration(hintText: 'Base URL')),
              const SizedBox(height: 10),
              TextField(
                  controller: _aiKey,
                  obscureText: true,
                  decoration: const InputDecoration(hintText: 'API Key')),
              const SizedBox(height: 10),
              TextField(
                  controller: _aiModel,
                  decoration: const InputDecoration(hintText: '模型名')),
              const SizedBox(height: 12),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    await s.setAiConfig(_aiBase.text.trim(),
                        _aiKey.text.trim(), _aiModel.text.trim());
                    _toast('已保存在本机');
                  },
                  child: const Text('保存配置',
                      style: TextStyle(color: SColors.gold)),
                ),
              ),
            ],
          ),
        ),
        const SizedBox(height: 16),
        GlassBox(
          child: const Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('账号安全',
                  style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600)),
              SizedBox(height: 10),
              Text('设备管理 / 二次验证 / 登录日志 将在 P1 开放',
                  style: TextStyle(fontSize: 12, color: SColors.muted)),
            ],
          ),
        ),
        const SizedBox(height: 24),
        Center(
          child: TextButton(
            onPressed: () => s.logout(),
            child: const Text('退出登录',
                style: TextStyle(color: SColors.danger, fontSize: 13)),
          ),
        ),
      ],
    );
  }
}

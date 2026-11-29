import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'brand.dart';
import 'scale.dart';
import 'member_page.dart';
import 'extras.dart';

import 'avatar_view.dart';
import 'avatar_upload.dart';
import 'permissions.dart';
class ProfilePage extends StatefulWidget {
  final AppState state;
  const ProfilePage({super.key, required this.state});

  @override
  State<ProfilePage> createState() => _ProfilePageState();
}

class _ProfilePageState extends State<ProfilePage> {
  bool _notifyOn = true;
  final _nameCtrl = TextEditingController();
  final _idCtrl = TextEditingController();
  final _aiBase = TextEditingController();
  final _aiKey = TextEditingController();
  final _aiModel = TextEditingController();

  int _points = 0;
  String _tier = 'free';
  bool _checkedIn = false;
  String _nextChangeAt = '';

  @override
  void initState() {
    super.initState();
    _nameCtrl.text = widget.state.nickname ?? '';
    _idCtrl.text = widget.state.starvenId ?? '';
    _aiBase.text = widget.state.aiBaseUrl ?? '';
    _aiKey.text = widget.state.aiKey ?? '';
    _aiModel.text = widget.state.aiModel ?? '';
    _loadNotify();
    _loadMe();
  }

  @override
  void dispose() {
    _nameCtrl.dispose();
    _idCtrl.dispose();
    _aiBase.dispose();
    _aiKey.dispose();
    _aiModel.dispose();
    super.dispose();
  }

  void _toast(String s) => ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(s), duration: const Duration(seconds: 2)));

  Future<void> _loadNotify() async {
    try {
      final r = await widget.state.api.get('/me/notify') as Map<String, dynamic>;
      if (mounted) setState(() => _notifyOn = r['same_enabled'] != false);
    } on ApiException catch (_) {
    } on NetException catch (_) {}
  }

  Future<void> _loadMe() async {
    try {
      final p = await widget.state.api.get('/me/points') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _points = (p['points'] ?? 0) as int;
        _tier = p['tier']?.toString() ?? 'free';
        _checkedIn = p['checked_in'] == true;
        _nextChangeAt = p['next_id_change_at']?.toString() ?? '';
      });
    } on ApiException catch (_) {
    } on NetException catch (_) {}
  }

  Future<void> _checkin() async {
    try {
      final r = await widget.state.api.post('/me/checkin') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _points = (r['points'] ?? _points) as int;
        _checkedIn = true;
      });
      _toast('签到成功，+${r['gained'] ?? 0} 积分');
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _redeem(String tier) async {
    try {
      final r = await widget.state.api.post('/me/member/redeem', {'tier': tier})
          as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _points = (r['points'] ?? _points) as int;
        _tier = r['tier']?.toString() ?? _tier;
      });
      _toast(tier == 'basic' ? '基础会员已开通' : '高级会员已开通');
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _changeId() async {
    final v = _idCtrl.text.trim().toUpperCase();
    if (v.isEmpty) {
      _toast('先填一个流星号');
      return;
    }
    try {
      final r = await widget.state.api
          .patch('/me/starven-id', {'starven_id': v}) as Map<String, dynamic>;
      await widget.state.setStarvenId(r['starven_id']?.toString() ?? v);
      _nextChangeAt = r['next_change_at']?.toString() ?? '';
      _toast('流星号已更新，30 天后可再改');
      setState(() {});
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  bool _uploadingAvatar = false;

  Future<void> _pickAvatarPhoto() async {
    if (_uploadingAvatar) return;
    final granted = await AppPermissions.ensureMicrophoneStorage();
    if (!granted && mounted) {
      AppPermissions.showDeniedHint(context, '读取相册');
      return;
    }
    try {
      final picker = ImagePicker();
      final x = await picker.pickImage(
          source: ImageSource.gallery, maxWidth: 1024, maxHeight: 1024, imageQuality: 85);
      if (x == null || !mounted) return;
      setState(() => _uploadingAvatar = true);
      final url = await AvatarUploader.uploadAndBind(widget.state.api, x.path);
      await widget.state.setAvatar(url: url);
      if (mounted) _toast('头像已更新');
    } catch (e) {
      if (mounted) _toast('头像上传失败：$e');
    } finally {
      if (mounted) setState(() => _uploadingAvatar = false);
    }
  }

  void _avatarSheet() {
    final k = widget.state.uiScale;
    showModalBottomSheet(
      context: context,
      backgroundColor: SColors.bgSoft,
      shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(22))),
      builder: (_) => Padding(
        padding: EdgeInsets.all(sc(18, k)),
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              mainAxisAlignment: MainAxisAlignment.spaceBetween,
              children: [
                Text('换一个形象',
                    style: TextStyle(fontSize: 16, color: SColors.gold)),
                TextButton.icon(
                  onPressed: _uploadingAvatar
                      ? null
                      : () {
                          Navigator.pop(context);
                          _pickAvatarPhoto();
                        },
                  icon: _uploadingAvatar
                      ? SizedBox(width: 14, height: 14,
                          child: CircularProgressIndicator(strokeWidth: 2))
                      : const Icon(Icons.photo_outlined, size: 16),
                  label: Text(_uploadingAvatar ? '上传中…' : '上传头像照片'),
                ),
              ],
            ),
            SizedBox(height: sc(14, k)),
            Wrap(
              spacing: 10,
              children: kAvatarEmojis.map((e) {
                final on = widget.state.avatarEmoji == e;
                return GestureDetector(
                  onTap: () {
                    widget.state.setAvatar(emoji: e);
                    setState(() {});
                  },
                  child: Container(
                    width: sc(44, k),
                    height: sc(44, k),
                    alignment: Alignment.center,
                    decoration: BoxDecoration(
                      color: on
                          ? SColors.gold.withValues(alpha: 0.2)
                          : Colors.white.withValues(alpha: 0.05),
                      borderRadius: BorderRadius.circular(14),
                      border: Border.all(
                          color: on ? SColors.gold : Colors.transparent),
                    ),
                    child: Text(e, style: TextStyle(fontSize: sc(22, k))),
                  ),
                );
              }).toList(),
            ),
            SizedBox(height: sc(16, k)),
            Text('头像框',
                style: TextStyle(fontSize: 13, color: SColors.muted)),
            SizedBox(height: sc(8, k)),
            Wrap(
              spacing: 8,
              children: kAvatarFrames.map((f) {
                final on = widget.state.avatarFrame == f;
                return ChoiceChip(
                  label: Text(f, style: TextStyle(fontSize: sc(11, k))),
                  selected: on,
                  selectedColor: SColors.gold.withValues(alpha: 0.22),
                  onSelected: (_) {
                    widget.state.setAvatar(frame: f);
                    setState(() {});
                  },
                );
              }).toList(),
            ),
            SizedBox(height: sc(14, k)),
          ],
        ),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final s = widget.state;
    final k = s.uiScale;
    final frame = frameColor(s.avatarFrame);
    return ListView(
      padding: EdgeInsets.fromLTRB(sc(18, k), sc(24, k), sc(18, k), 120),
      children: [
        Text('我',
            style: brushStyle(fontSize: sc(26, k), letterSpacing: 4)),
        SizedBox(height: sc(18, k)),

        // ── 身份卡：头像 / 头像框 / 昵称 / 流星号 ──
        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Row(
            children: [
              GestureDetector(
                onTap: _avatarSheet,
                child: Container(
                  width: sc(58, k),
                  height: sc(58, k),
                  alignment: Alignment.center,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: SColors.gold.withValues(alpha: 0.12),
                    border: Border.all(
                        color: frame.withValues(alpha: 0.95),
                        width: s.avatarFrame == '无框' ? 0 : 2.2),
                    boxShadow: [
                      if (s.avatarFrame != '无框')
                        BoxShadow(
                            color: frame.withValues(alpha: 0.35),
                            blurRadius: 12),
                    ],
                  ),
                  child: ClipOval(
                    child: s.avatarUrl.isNotEmpty
                        ? Image.network(s.avatarUrl,
                            width: sc(58, k), height: sc(58, k), fit: BoxFit.cover,
                            errorBuilder: (_, __, ___) =>
                                Text(s.avatarEmoji, style: TextStyle(fontSize: sc(28, k))))
                        : Text(s.avatarEmoji, style: TextStyle(fontSize: sc(28, k))),
                  ),
                ),
              ),
              SizedBox(width: sc(14, k)),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(s.nickname ?? '伙伴',
                        style: TextStyle(
                            fontSize: sc(18, k),
                            fontWeight: FontWeight.w700)),
                    SizedBox(height: sc(4, k)),
                    GestureDetector(
                      onTap: () {
                        Clipboard.setData(
                            ClipboardData(text: s.starvenId ?? ''));
                        _toast('流星号已复制');
                      },
                      child: Text(s.starvenId ?? '',
                          style: TextStyle(
                              fontSize: sc(12, k), color: SColors.gold)),
                    ),
                  ],
                ),
              ),
              IconButton(
                onPressed: _avatarSheet,
                icon: Icon(Icons.edit_outlined,
                    size: sc(18, k), color: SColors.muted),
              ),
            ],
          ),
        ),
        SizedBox(height: sc(14, k)),

        // ── 积分与会员 ──
        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('积分与会员',
                      style: TextStyle(
                          fontSize: sc(15, k),
                          fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Container(
                    padding: EdgeInsets.symmetric(
                        horizontal: sc(9, k), vertical: sc(3, k)),
                    decoration: BoxDecoration(
                      color: SColors.gold.withValues(alpha: 0.15),
                      borderRadius: BorderRadius.circular(10),
                    ),
                    child: Text(tierName(_tier),
                        style: TextStyle(
                            fontSize: sc(10.5, k), color: SColors.gold)),
                  ),
                ],
              ),
              SizedBox(height: sc(12, k)),
              Row(
                children: [
                  Text('$_points',
                      style: TextStyle(
                          fontSize: sc(26, k),
                          color: SColors.gold,
                          fontWeight: FontWeight.w700)),
                  SizedBox(width: sc(6, k)),
                  Text('积分',
                      style: TextStyle(
                          fontSize: sc(11, k), color: SColors.muted)),
                  const Spacer(),
                  FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: _checkedIn
                          ? SColors.goldDim.withValues(alpha: 0.3)
                          : SColors.gold,
                      foregroundColor: SColors.bg,
                      padding: EdgeInsets.symmetric(
                          horizontal: sc(14, k), vertical: sc(8, k)),
                    ),
                    onPressed: _checkedIn ? null : _checkin,
                    child: Text(_checkedIn ? '今日已签到' : '每日签到 +10',
                        style: TextStyle(fontSize: sc(11.5, k))),
                  ),
                ],
              ),
              SizedBox(height: sc(12, k)),
              Text('积分可兑换会员 · 基础会员 300 / 高级会员 900',
                  style: TextStyle(
                      fontSize: sc(10.5, k), color: SColors.muted)),
              SizedBox(height: sc(4, k)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton.icon(
                  onPressed: () => Navigator.of(context).push(
                    MaterialPageRoute(
                      builder: (_) => MemberPage(state: widget.state),
                    ),
                  ),
                  icon: Icon(Icons.workspace_premium_outlined,
                      size: 16, color: SColors.gold),
                  label: Text('会员中心 · 徽章 / 流水 / 权益',
                      style: TextStyle(
                          fontSize: 11.5, color: SColors.gold)),
                ),
              ),
              SizedBox(height: sc(4, k)),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SColors.gold,
                        side: BorderSide(color: SColors.goldDim),
                      ),
                      onPressed: () => openExtra(context, widget.state, 'points'),
                      child: Text('积分中心 · 做任务领积分',
                          style: TextStyle(fontSize: sc(10.5, k))),
                    ),
                  ),
                  SizedBox(width: sc(8, k)),
                  Expanded(
                    child: OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        foregroundColor: SColors.gold,
                        side: BorderSide(color: SColors.goldDim),
                      ),
                      onPressed: () => openExtra(context, widget.state, 'theme'),
                      child: Text('外观 · 主色与大小',
                          style: TextStyle(fontSize: sc(10.5, k))),
                    ),
                  ),
                ],
              ),
              SizedBox(height: sc(6, k)),
              Row(
                children: [
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _redeem('basic'),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: SColors.gold,
                          side: BorderSide(color: SColors.goldDim)),
                      child: Text('兑基础会员',
                          style: TextStyle(fontSize: sc(11.5, k))),
                    ),
                  ),
                  SizedBox(width: sc(10, k)),
                  Expanded(
                    child: OutlinedButton(
                      onPressed: () => _redeem('pro'),
                      style: OutlinedButton.styleFrom(
                          foregroundColor: SColors.gold,
                          side: BorderSide(color: SColors.goldDim)),
                      child: Text('兑高级会员',
                          style: TextStyle(fontSize: sc(11.5, k))),
                    ),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sc(14, k)),

        // ── 显示大小（第一版按钮偏大，默认已收小）──
        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('显示大小',
                      style: TextStyle(
                          fontSize: sc(14, k),
                          fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text('${(s.uiScale * 100).round()}%',
                      style: TextStyle(
                          fontSize: sc(11, k), color: SColors.gold)),
                ],
              ),
              Text('字体与图标一起缩放，实时生效',
                  style: TextStyle(
                      fontSize: sc(10.5, k), color: SColors.muted)),
              Slider(
                value: s.uiScale,
                min: kMinUiScale,
                max: kMaxUiScale,
                divisions: 8,
                activeColor: SColors.gold,
                onChanged: (v) => s.setUiScale(v),
              ),
              Text('预览：流星让同频的人先遇见',
                  style: TextStyle(fontSize: sc(13, k))),
            ],
          ),
        ),
        SizedBox(height: sc(14, k)),

        // ── 昵称 ──
        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text('昵称',
                  style: TextStyle(fontSize: 12.5, color: SColors.muted)),
              SizedBox(height: sc(8, k)),
              Row(
                children: [
                  Expanded(
                      child: TextField(
                    controller: _nameCtrl,
                    decoration: const InputDecoration(hintText: '改个名字'),
                  )),
                  SizedBox(width: sc(8, k)),
                  FilledButton(
                    style: FilledButton.styleFrom(
                        backgroundColor: SColors.gold,
                        foregroundColor: SColors.bg,
                        padding: EdgeInsets.symmetric(
                            horizontal: sc(14, k), vertical: sc(10, k))),
                    onPressed: () async {
                      try {
                        await s.api.patch(
                            '/me', {'nickname': _nameCtrl.text.trim()});
                        await s.setProfile(name: _nameCtrl.text.trim());
                        _toast('已更新');
                      } on ApiException catch (e) {
                        _toast(e.message);
                      } on NetException catch (e) {
                        _toast(e.message);
                      }
                    },
                    child: Text('保存', style: TextStyle(fontSize: sc(12, k))),
                  ),
                ],
              ),
            ],
          ),
        ),
        SizedBox(height: sc(14, k)),

        // ── 流星号：一个月只能改一次 ──
        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  Text('流星号',
                      style: TextStyle(
                          fontSize: sc(13.5, k),
                          fontWeight: FontWeight.w600)),
                  const Spacer(),
                  Text('30 天可改一次',
                      style: TextStyle(
                          fontSize: sc(10.5, k), color: SColors.muted)),
                ],
              ),
              if (_nextChangeAt.isNotEmpty)
                Padding(
                  padding: EdgeInsets.only(top: sc(4, k)),
                  child: Text('下次可改：$_nextChangeAt',
                      style: TextStyle(
                          fontSize: sc(10.5, k), color: SColors.muted)),
                ),
              SizedBox(height: sc(8, k)),
              TextField(
                controller: _idCtrl,
                decoration: const InputDecoration(
                    hintText: 'SV- 加 6 位大写字母或数字'),
              ),
              SizedBox(height: sc(8, k)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: _changeId,
                  child: Text('修改流星号',
                      style: TextStyle(color: SColors.gold)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sc(14, k)),

        GlassBox(
          child: SwitchListTile(
            contentPadding: EdgeInsets.zero,
            value: _notifyOn,
            activeColor: SColors.gold,
            title: const Text('有人和你同频时提醒我',
                style: TextStyle(fontSize: 13.5)),
            subtitle: Text('每天最多 2 条，不轰炸',
                style: TextStyle(fontSize: 10.5, color: SColors.muted)),
            onChanged: (v) async {
              setState(() => _notifyOn = v);
              try {
                await s.api.patch('/me/notify', {'same_enabled': v});
              } on ApiException catch (e) {
                _toast(e.message);
              } on NetException catch (e) {
                _toast(e.message);
              }
            },
          ),
        ),
        SizedBox(height: sc(14, k)),

        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('接入自己的 AI（BYOK）',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              SizedBox(height: sc(4, k)),
              Text('密钥只存在本机，不上传服务器',
                  style: TextStyle(fontSize: 10.5, color: SColors.muted)),
              SizedBox(height: sc(12, k)),
              TextField(
                  controller: _aiBase,
                  decoration: const InputDecoration(hintText: 'Base URL')),
              SizedBox(height: sc(8, k)),
              TextField(
                  controller: _aiKey,
                  obscureText: true,
                  decoration: const InputDecoration(hintText: 'API Key')),
              SizedBox(height: sc(8, k)),
              TextField(
                  controller: _aiModel,
                  decoration: const InputDecoration(hintText: '模型名')),
              SizedBox(height: sc(8, k)),
              Align(
                alignment: Alignment.centerRight,
                child: TextButton(
                  onPressed: () async {
                    await s.setAiConfig(_aiBase.text.trim(),
                        _aiKey.text.trim(), _aiModel.text.trim());
                    _toast('已保存在本机');
                  },
                  child: Text('保存配置',
                      style: TextStyle(color: SColors.gold)),
                ),
              ),
            ],
          ),
        ),
        SizedBox(height: sc(14, k)),

        GlassBox(
          padding: EdgeInsets.all(sc(16, k)),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              const Text('更多自定义',
                  style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600)),
              SizedBox(height: sc(8, k)),
              Text(
                  '主题色 / 头像上传 / 头像框商城 / 主页背景 / 桌面小组件 将在后续批次开放',
                  style: TextStyle(fontSize: 11, color: SColors.muted)),
            ],
          ),
        ),
        SizedBox(height: sc(20, k)),
        Center(
          child: TextButton(
            onPressed: () => s.logout(),
            child: Text('退出登录',
                style: TextStyle(color: SColors.danger, fontSize: 12.5)),
          ),
        ),
      ],
    );
  }
}

Color frameColor(String f) => switch (f) {
      '月白' => const Color(0xFFE8E4DA),
      '青岚' => const Color(0xFF7FB3D5),
      '绯樱' => const Color(0xFFE58FA8),
      _ => SColors.gold,
    };

String tierName(String t) => switch (t) {
      'basic' => '基础会员',
      'pro' => '高级会员',
      _ => '普通用户',
    };

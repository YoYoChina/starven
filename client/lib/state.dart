import 'package:flutter/material.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';
import 'scale.dart';
import 'theme.dart';

/// 头像框预设（第一批先做本地外观，后续接 /me 同步到云端）。
const List<String> kAvatarFrames = ['流金', '月白', '青岚', '绯樱', '无框'];
const List<String> kAvatarEmojis = ['🌠', '🌙', '☄️', '🪐', '🎧', '📷', '🎬', '🍃'];

class AppState extends ChangeNotifier {
  final Api api = Api();
  final StarvenSocket socket = StarvenSocket();

  String? token;
  String? userId;
  String? starvenId;
  String? nickname;
  String? aiBaseUrl;
  String? aiKey;
  String? aiModel;

  double uiScale = kDefaultUiScale;
  String avatarEmoji = kAvatarEmojis.first;
  String avatarFrame = kAvatarFrames.first;
  String avatarUrl = ''; // 自定义头像直链（空=用 emoji 形象）
  int accentValue = 0xFFE8B25C;

  bool _ready = false;
  bool get ready => _ready;
  bool get loggedIn => token != null && token!.isNotEmpty;

  Future<void> restore() async {
    final sp = await SharedPreferences.getInstance();
    token = sp.getString('token');
    userId = sp.getString('user_id');
    starvenId = sp.getString('starven_id');
    nickname = sp.getString('nickname');
    aiBaseUrl = sp.getString('ai_base');
    aiKey = sp.getString('ai_key');
    aiModel = sp.getString('ai_model');
    uiScale = clampScale(sp.getDouble('ui_scale') ?? kDefaultUiScale);
    avatarEmoji = sp.getString('avatar_emoji') ?? kAvatarEmojis.first;
    avatarFrame = sp.getString('avatar_frame') ?? kAvatarFrames.first;
    avatarUrl = sp.getString('avatar_url') ?? '';
    accentValue = sp.getInt('accent') ?? 0xFFE8B25C;
    SColors.applyAccent(Color(accentValue));
    api.token = token;
    _ready = true;
    if (loggedIn) { socket.connect(token!); refreshAvatar(); }
    notifyListeners();
  }

  Future<void> applyLogin(Map<String, dynamic> data) async {
    token = data['access_token']?.toString();
    final u = data['user'] as Map<String, dynamic>? ?? {};
    userId = u['id']?.toString();
    starvenId = u['starven_id']?.toString();
    nickname = u['nickname']?.toString();
    avatarEmoji = (u['avatar_emoji']?.toString() ?? '').isNotEmpty
        ? u['avatar_emoji'].toString()
        : avatarEmoji;
    avatarFrame = (u['avatar_frame']?.toString() ?? '').isNotEmpty
        ? u['avatar_frame'].toString()
        : avatarFrame;
    api.token = token;
    final sp = await SharedPreferences.getInstance();
    await sp.setString('token', token ?? '');
    await sp.setString('user_id', userId ?? '');
    await sp.setString('starven_id', starvenId ?? '');
    await sp.setString('nickname', nickname ?? '');
    if (token != null) { socket.connect(token!); refreshAvatar(); }
    notifyListeners();
  }

  Future<void> refreshAvatar() async {
    try {
      final d = await api.get('/me/avatar') as Map<String, dynamic>;
      final u = d['avatar_url']?.toString() ?? '';
      avatarUrl = u;
      final sp = await SharedPreferences.getInstance();
      await sp.setString('avatar_url', u);
      notifyListeners();
    } catch (_) {}
  }

  Future<void> setProfile({String? name}) async {
    if (name != null) nickname = name;
    final sp = await SharedPreferences.getInstance();
    if (name != null) await sp.setString('nickname', name);
    notifyListeners();
  }

  Future<void> setUiScale(double v) async {
    uiScale = clampScale(v);
    final sp = await SharedPreferences.getInstance();
    await sp.setDouble('ui_scale', uiScale);
    notifyListeners();
  }

  Future<void> setAvatar({String? emoji, String? frame, String? url}) async {
    if (url != null) avatarUrl = url;
    if (emoji != null) avatarEmoji = emoji;
    if (frame != null) avatarFrame = frame;
    final sp = await SharedPreferences.getInstance();
    if (emoji != null) await sp.setString('avatar_emoji', emoji);
    if (frame != null) await sp.setString('avatar_frame', frame);
    if (url != null) await sp.setString('avatar_url', url);
    notifyListeners();
  }

  Future<void> setAccent(int argb) async {
    accentValue = argb;
    SColors.applyAccent(Color(argb));
    final sp = await SharedPreferences.getInstance();
    await sp.setInt('accent', argb);
    notifyListeners();
  }

  Future<void> resetAccent() => setAccent(0xFFE8B25C);

  Future<void> setStarvenId(String id) async {
    starvenId = id;
    final sp = await SharedPreferences.getInstance();
    await sp.setString('starven_id', id);
    notifyListeners();
  }

  Future<void> setAiConfig(String base, String key, String model) async {
    aiBaseUrl = base;
    aiKey = key;
    aiModel = model;
    final sp = await SharedPreferences.getInstance();
    await sp.setString('ai_base', base);
    await sp.setString('ai_key', key);
    await sp.setString('ai_model', model);
    notifyListeners();
  }

  /// 从后台回到前台时调：HTTP 下次请求自会重试，长连接这里立刻补。
  void onResumed() => socket.reconnectIfNeeded();

  Future<void> logout() async {
    socket.disconnect();
    token = null;
    userId = null;
    starvenId = null;
    nickname = null;
    api.token = null;
    final sp = await SharedPreferences.getInstance();
    await sp.remove('token');
    await sp.remove('user_id');
    await sp.remove('starven_id');
    await sp.remove('nickname');
    notifyListeners();
  }
}

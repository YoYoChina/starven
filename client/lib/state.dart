import 'package:flutter/foundation.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'api.dart';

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
    api.token = token;
    _ready = true;
    if (loggedIn) socket.connect(token!);
    notifyListeners();
  }

  Future<void> applyLogin(Map<String, dynamic> data) async {
    token = data['access_token']?.toString();
    final u = data['user'] as Map<String, dynamic>? ?? {};
    userId = u['id']?.toString();
    starvenId = u['starven_id']?.toString();
    nickname = u['nickname']?.toString();
    api.token = token;
    final sp = await SharedPreferences.getInstance();
    await sp.setString('token', token ?? '');
    await sp.setString('user_id', userId ?? '');
    await sp.setString('starven_id', starvenId ?? '');
    await sp.setString('nickname', nickname ?? '');
    if (token != null) socket.connect(token!);
    notifyListeners();
  }

  Future<void> setProfile({String? name}) async {
    if (name != null) nickname = name;
    final sp = await SharedPreferences.getInstance();
    if (name != null) await sp.setString('nickname', name);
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

import 'package:flutter/material.dart';
import 'api.dart';
import 'state.dart';
import 'theme.dart';
import 'glass.dart';
import 'scale.dart';

/// 会员中心（第 3 批）：积分、连签、两档会员权益、徽章、流水、兑换记录。
/// 积分与会员是产品里很重要的一块，单独占一页，不再挤在「我」里。
class MemberPage extends StatefulWidget {
  final AppState state;
  const MemberPage({super.key, required this.state});

  @override
  State<MemberPage> createState() => _MemberPageState();
}

class _MemberPageState extends State<MemberPage> {
  int _points = 0;
  String _tier = 'free';
  int _streak = 0;
  bool _checkedIn = false;
  int _mediaCapMb = 5;
  int _seatLimit = 8;
  String _expiresAt = '';
  List<Map<String, dynamic>> _badges = [];
  List<Map<String, dynamic>> _logs = [];
  List<Map<String, dynamic>> _history = [];
  bool _busy = true;
  String? _error;

  @override
  void initState() {
    super.initState();
    _load();
  }

  Future<void> _load() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final api = widget.state.api;
      final p = await api.get('/me/points') as Map<String, dynamic>;
      final b = await api.get('/me/badges') as Map<String, dynamic>;
      final l = await api.get('/me/points/logs') as Map<String, dynamic>;
      final h = await api.get('/me/member/history') as Map<String, dynamic>;
      if (!mounted) return;
      setState(() {
        _points = (p['points'] ?? 0) as int;
        _tier = p['tier']?.toString() ?? 'free';
        _streak = (p['streak'] ?? 0) as int;
        _checkedIn = p['checked_in'] == true;
        _mediaCapMb = (p['media_cap_mb'] ?? 5) as int;
        _seatLimit = (p['call_seat_limit'] ?? 8) as int;
        _expiresAt = h['expires_at']?.toString() ?? '';
        _badges = (b['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _logs = (l['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _history = (h['items'] as List? ?? []).cast<Map<String, dynamic>>();
        _busy = false;
      });
    } on ApiException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _busy = false;
      });
    } on NetException catch (e) {
      if (mounted) setState(() {
        _error = e.message;
        _busy = false;
      });
    }
  }

  void _toast(String s) => ScaffoldMessenger.of(context)
      .showSnackBar(SnackBar(content: Text(s),
          duration: const Duration(seconds: 2)));

  Future<void> _checkin() async {
    try {
      final r = await widget.state.api.post('/me/checkin')
          as Map<String, dynamic>;
      _toast('签到成功，+${r['gained'] ?? 0} 积分');
      await _load();
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  Future<void> _redeem(String tier, int cost) async {
    if (_points < cost) {
      _toast('还差 ${cost - _points} 积分，多聊聊就有了');
      return;
    }
    try {
      await widget.state.api.post('/me/member/redeem', {'tier': tier});
      _toast(tier == 'basic' ? '基础会员已开通 30 天' : '高级会员已开通 30 天');
      await _load();
    } on ApiException catch (e) {
      _toast(e.message);
    } on NetException catch (e) {
      _toast(e.message);
    }
  }

  @override
  Widget build(BuildContext context) {
    final k = widget.state.uiScale;
    return Scaffold(
      backgroundColor: Colors.transparent,
      appBar: AppBar(
        title: Text('积分与会员',
            style: TextStyle(
                fontSize: sc(16, k), fontWeight: FontWeight.w700)),
      ),
      body: RefreshIndicator(
        color: SColors.gold,
        onRefresh: _load,
        child: _busy
            ? const Center(child: CircularProgressIndicator())
            : ListView(
                padding: EdgeInsets.fromLTRB(
                    sc(16, k), sc(8, k), sc(16, k), 110),
                children: [
                  if (_error != null)
                    Padding(
                      padding: EdgeInsets.only(bottom: sc(10, k)),
                      child: Text(_error!,
                          style: TextStyle(
                              fontSize: sc(11, k),
                              color: SColors.danger)),
                    ),
                  _pointsCard(k),
                  SizedBox(height: sc(12, k)),
                  _tierCard(k),
                  SizedBox(height: sc(12, k)),
                  _taskCard(k),
                  SizedBox(height: sc(12, k)),
                  _badgeCard(k),
                  SizedBox(height: sc(12, k)),
                  _logsCard(k),
                  SizedBox(height: sc(12, k)),
                  if (_history.isNotEmpty) _historyCard(k),
                ],
              ),
      ),
    );
  }

  Widget _pointsCard(double k) => GlassBox(
        tint: SColors.gold,
        padding: EdgeInsets.all(sc(18, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Row(
              children: [
                Text('我的积分',
                    style: TextStyle(
                        fontSize: sc(13, k), color: SColors.gold)),
                const Spacer(),
                Text(tierName(_tier),
                    style: TextStyle(
                        fontSize: sc(11, k), color: SColors.cream)),
              ],
            ),
            SizedBox(height: sc(10, k)),
            Row(
              crossAxisAlignment: CrossAxisAlignment.end,
              children: [
                Text('$_points',
                    style: TextStyle(
                        fontSize: sc(34, k),
                        fontWeight: FontWeight.w700,
                        color: SColors.gold)),
                SizedBox(width: sc(8, k)),
                Padding(
                  padding: EdgeInsets.only(bottom: sc(6, k)),
                  child: Text('分',
                      style: TextStyle(
                          fontSize: sc(12, k), color: SColors.muted)),
                ),
                const Spacer(),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: _checkedIn
                        ? SColors.goldDim.withValues(alpha: 0.3)
                        : SColors.cream,
                    foregroundColor: SColors.bg,
                    padding: EdgeInsets.symmetric(
                        horizontal: sc(14, k), vertical: sc(9, k)),
                  ),
                  onPressed: _checkedIn ? null : _checkin,
                  child: Text(_checkedIn ? '今日已签到' : '签到 +10',
                      style: TextStyle(fontSize: sc(11.5, k))),
                ),
              ],
            ),
            SizedBox(height: sc(10, k)),
            Row(
              children: [
                const Icon(Icons.local_fire_department,
                    color: SColors.gold, size: 16),
                SizedBox(width: sc(6, k)),
                Text('连续签到 $_streak 天',
                    style: TextStyle(
                        fontSize: sc(11.5, k), color: SColors.cream)),
                const Spacer(),
                Text(
                  _expiresAt.isEmpty
                      ? '会员未开通'
                      : '会员至 ${_expiresAt.length > 10 ? _expiresAt.substring(0, 10) : _expiresAt}',
                  style: TextStyle(
                      fontSize: sc(10, k), color: SColors.muted),
                ),
              ],
            ),
          ],
        ),
      );

  Widget _tierCard(double k) => GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('会员权益',
                style: TextStyle(
                    fontSize: sc(14, k),
                    fontWeight: FontWeight.w700,
                    color: SColors.gold)),
            SizedBox(height: sc(6, k)),
            Text('积分兑换，30 天有效 · 不卖钱，只靠参与',
                style: TextStyle(
                    fontSize: sc(10.5, k), color: SColors.muted)),
            SizedBox(height: sc(12, k)),
            Row(
              children: [
                Expanded(child: _tierCol(k, '普通', '免费',
                    ['图片语音 5MB', '语音房 8 席', '基础头像框'], false)),
                SizedBox(width: sc(8, k)),
                Expanded(child: _tierCol(k, '基础会员', '300 积分',
                    ['图片语音 20MB', '语音房 16 席', '月白头像框'],
                    _tier == 'basic')),
                SizedBox(width: sc(8, k)),
                Expanded(child: _tierCol(k, '高级会员', '900 积分',
                    ['图片语音 50MB', '语音房 32 席', '全部头像框'], _tier == 'pro')),
              ],
            ),
            SizedBox(height: sc(12, k)),
            Row(
              children: [
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _redeem('basic', 300),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SColors.gold,
                      side: const BorderSide(color: SColors.goldDim),
                    ),
                    child: Text('兑基础 · 300',
                        style: TextStyle(fontSize: sc(11, k))),
                  ),
                ),
                SizedBox(width: sc(8, k)),
                Expanded(
                  child: OutlinedButton(
                    onPressed: () => _redeem('pro', 900),
                    style: OutlinedButton.styleFrom(
                      foregroundColor: SColors.gold,
                      side: const BorderSide(color: SColors.goldDim),
                    ),
                    child: Text('兑高级 · 900',
                        style: TextStyle(fontSize: sc(11, k))),
                  ),
                ),
              ],
            ),
            SizedBox(height: sc(6, k)),
            Text('当前实际权益：图片语音 $_mediaCapMb MB · 语音房 $_seatLimit 席',
                style: TextStyle(
                    fontSize: sc(10, k), color: SColors.muted)),
          ],
        ),
      );

  Widget _tierCol(double k, String name, String price,
      List<String> perks, bool active) {
    return Container(
      padding: EdgeInsets.all(sc(10, k)),
      decoration: BoxDecoration(
        color: active
            ? SColors.gold.withValues(alpha: 0.14)
            : Colors.white.withValues(alpha: 0.04),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(
          color: active ? SColors.gold : Colors.white.withValues(alpha: 0.10),
        ),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(name,
              style: TextStyle(
                  fontSize: sc(11.5, k),
                  fontWeight: FontWeight.w700,
                  color: active ? SColors.gold : SColors.cream)),
          SizedBox(height: sc(3, k)),
          Text(price,
              style: TextStyle(
                  fontSize: sc(10, k), color: SColors.muted)),
          SizedBox(height: sc(8, k)),
          ...perks.map((p) => Padding(
                padding: EdgeInsets.only(bottom: sc(3, k)),
                child: Text('· $p',
                    style: TextStyle(
                        fontSize: sc(9.5, k), color: SColors.muted)),
              )),
        ],
      ),
    );
  }

  Widget _taskCard(double k) => GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('积分怎么来',
                style: TextStyle(
                    fontSize: sc(13.5, k), fontWeight: FontWeight.w600)),
            SizedBox(height: sc(8, k)),
            ...<List<String>>[
              ['每日签到', '+10 / 天'],
              ['答今日一问', '+2 / 天'],
              ['发消息', '+1，每天最多 10 条计分'],
              ['也想要同款', '+1，每天最多 5 次'],
              ['参与话题共创 / 提名', '+2 / +3'],
            ].map((e) => Padding(
                  padding: EdgeInsets.only(bottom: sc(5, k)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(e[0],
                            style: TextStyle(fontSize: sc(11.5, k))),
                      ),
                      Text(e[1],
                          style: TextStyle(
                              fontSize: sc(10.5, k),
                              color: SColors.gold)),
                    ],
                  ),
                )),
          ],
        ),
      );

  Widget _badgeCard(double k) {
    final earned = _badges.where((b) => b['earned'] == true).length;
    return GlassBox(
      padding: EdgeInsets.all(sc(16, k)),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Text('身份徽章',
                  style: TextStyle(
                      fontSize: sc(13.5, k),
                      fontWeight: FontWeight.w600)),
              const Spacer(),
              Text('已点亮 $earned / ${_badges.length}',
                  style: TextStyle(
                      fontSize: sc(10.5, k), color: SColors.gold)),
            ],
          ),
          SizedBox(height: sc(4, k)),
          Text('由行为自然获得，不售卖',
              style: TextStyle(
                  fontSize: sc(10, k), color: SColors.muted)),
          SizedBox(height: sc(10, k)),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: _badges.map((b) {
              final on = b['earned'] == true;
              final p = (b['progress'] ?? 0) as int;
              final t = (b['target'] ?? 1) as int;
              return Container(
                width: sc(96, k),
                padding: EdgeInsets.all(sc(9, k)),
                decoration: BoxDecoration(
                  color: on
                      ? SColors.gold.withValues(alpha: 0.14)
                      : Colors.white.withValues(alpha: 0.04),
                  borderRadius: BorderRadius.circular(12),
                ),
                child: Column(
                  children: [
                    Text(b['icon']?.toString() ?? '🏅',
                        style: TextStyle(
                            fontSize: sc(20, k),
                            color: on ? null : SColors.muted)),
                    SizedBox(height: sc(4, k)),
                    Text(b['name']?.toString() ?? '',
                        style: TextStyle(
                            fontSize: sc(10.5, k),
                            color: on ? SColors.gold : SColors.muted)),
                    SizedBox(height: sc(3, k)),
                    Text(on ? '已点亮' : '$p / $t',
                        style: TextStyle(
                            fontSize: sc(9, k), color: SColors.muted)),
                  ],
                ),
              );
            }).toList(),
          ),
        ],
      ),
    );
  }

  Widget _logsCard(double k) => GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('积分流水',
                style: TextStyle(
                    fontSize: sc(13.5, k), fontWeight: FontWeight.w600)),
            SizedBox(height: sc(8, k)),
            if (_logs.isEmpty)
              Text('还没有记录，去签到或答一题吧',
                  style: TextStyle(
                      fontSize: sc(11, k), color: SColors.muted))
            else
              ..._logs.take(12).map((l) {
                final d = (l['delta'] ?? 0) as int;
                final ts = l['created_at']?.toString() ?? '';
                return Padding(
                  padding: EdgeInsets.only(bottom: sc(6, k)),
                  child: Row(
                    children: [
                      Expanded(
                        child: Text(l['reason']?.toString() ?? '',
                            style: TextStyle(fontSize: sc(11.5, k))),
                      ),
                      Text(ts.length >= 10 ? ts.substring(5, 10) : '',
                          style: TextStyle(
                              fontSize: sc(9.5, k),
                              color: SColors.muted)),
                      SizedBox(width: sc(10, k)),
                      Text(d > 0 ? '+$d' : '$d',
                          style: TextStyle(
                              fontSize: sc(11.5, k),
                              color: d > 0
                                  ? SColors.gold
                                  : SColors.danger)),
                    ],
                  ),
                );
              }),
          ],
        ),
      );

  Widget _historyCard(double k) => GlassBox(
        padding: EdgeInsets.all(sc(16, k)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text('兑换记录',
                style: TextStyle(
                    fontSize: sc(13.5, k), fontWeight: FontWeight.w600)),
            SizedBox(height: sc(8, k)),
            ..._history.take(8).map((h) {
              final ts = h['created_at']?.toString() ?? '';
              return Padding(
                padding: EdgeInsets.only(bottom: sc(5, k)),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(tierName(h['tier']?.toString() ?? ''),
                          style: TextStyle(fontSize: sc(11.5, k))),
                    ),
                    Text(ts.length >= 10 ? ts.substring(0, 10) : '',
                        style: TextStyle(
                            fontSize: sc(10, k), color: SColors.muted)),
                    SizedBox(width: sc(10, k)),
                    Text('-${h['cost'] ?? 0}',
                        style: TextStyle(
                            fontSize: sc(11, k), color: SColors.danger)),
                  ],
                ),
              );
            }),
          ],
        ),
      );
}

String tierName(String t) => switch (t) {
      'basic' => '基础会员',
      'pro' => '高级会员',
      _ => '普通用户',
    };

/// 服务器地址。打包时可用 --dart-define=STARVEN_BASE=https://xxx 覆盖。
/// 默认指向现有官网同域，后端通过 Nginx 把 /api /ws 分流走。
/// 工程代号 starven 保留不变（包名不能改，否则老用户无法覆盖升级）。
const String kBaseUrl = String.fromEnvironment(
  'STARVEN_BASE',
  defaultValue: 'https://m.starven.cn',
);

String get kApiBase => '$kBaseUrl/api';

String get kWsUrl {
  final u = kBaseUrl
      .replaceFirst('https://', 'wss://')
      .replaceFirst('http://', 'ws://');
  return '$u/ws';
}

const String kAppName = '流星';

// v0.5.0 构建标记：全量收口版（仅用于触发单 tag 构建，不改行为）

# 第 1 批交付说明 · 流星

## 改动文件

**新增**
- `client/lib/brand.dart` — 品牌文案 + 笔锋标题 + 流星轨迹线
- `client/lib/scale.dart` — 全局显示尺寸系数
- `client/lib/feed_page.dart` — 动态页（运营位 / 今日一问入口 / 种子流 / 同款）
- `server/internal/app/me.go` — 积分、签到、会员兑换、流星号 30 天一改
- `server/internal/app/feed.go` — 动态流 + 也想要同款
- `server/internal/db/seed_content.sql` — 官方种子内容池 120 条
- `ROADMAP.md` / `BATCH_1.md`

**重写**
- `client/lib/main.dart`（全局 textScaler + 前后台重连）、`main_shell.dart`（3 tab 导航）
- `client/lib/api.dart`（超时重试 + WS 指数退避重连 + 非 JSON 明确报错）
- `client/lib/state.dart`（字号、头像、流星号持久化）
- `client/lib/login_page.dart`、`chat_page.dart`、`profile_page.dart`（品牌 / 昵称 / 积分 / 外观 / 自定义）
- `server/internal/db/db.go`（官方账号、默认会话改名、种子灌入）
- `README.md`

**小改**
- `client/lib/config.dart`、`theme.dart`、`pubspec.yaml`、`pulse_page.dart`
- `server/internal/app/router.go`（6 个新路由）、`ws.go`（hello 帧）、`server.go`、`pulse.go`
- `server/internal/db/schema.sql`（P1 新表）、`server/cmd/starven/main.go`
- `scripts/prepare_android.py`（桌面名「流星」）、`server/deploy.sh` 注释

## 有意保留的旧字样

`server/internal/db/db.go` 里 `'星湾小圈', '星光小圈'` 是 **迁移匹配用的旧值**，用于把老库已存在的默认会话自动改名成「流星圈」；删了就升级不干净。代码里没有任何面向用户还显示旧品牌的地方。

`cn.starven` 包名、`starven` 工程名、`m.starven.cn` 域名全部保留 —— 改包名会导致无法覆盖安装。

## 验证清单（部署后逐条看）

- [ ] `curl https://m.starven.cn/api/health` → `"service":"starven"`
- [ ] `curl https://m.starven.cn/api/feed` → `items` 有 120 条、`topic` 是本周主线
- [ ] 新装 APK 桌面名是「流星」，登录页大字是带流星线的「流星」
- [ ] 底部导航是 聊天 / 动态 / 我；动态页顶部有运营话题 + 今日一问入口
- [ ] 聊天里每条消息都有昵称，自己那条是「我 · xxx」
- [ ] 飞行模式 10 秒再恢复，不用重进 App，顶部「正在重新连接」会自己消失
- [ ] 「我」里拖显示大小滑块，字体与图标实时变小/变大
- [ ] 每日签到 +10，积分够时兑换基础/高级会员成功
- [ ] 改流星号一次成功，再改提示「30 天内只能改一次」

## 诚实说明

- 沙盒里**没有 Go / Flutter 工具链**，本批代码做了静态检查（引用完整性、路由注册、括号平衡、种子 120 条、品牌残留），**没有实编译**。按现有流程推 GitHub 后由 Actions 出 APK、服务器上 `docker compose up -d --build api` 编译后端；有编译报错把红字贴我，我改完你重跑。
- 音乐播放器、语音房、实时语音通话、实时定位、在线实时传文件、桌面小组件等**本批未做**，全部排在 `ROADMAP.md`，不是遗漏。
- 积分会员本批是**数据层 + 签到 + 兑换**，暂不含支付、权益差异化和会员页视觉（第 3 批）。
- 头像与头像框本批是**本机存储**，还没同步到云端（第 7 批接 `/me` 同步）。
- 种子内容都是官方编辑部署名，匿名破冰问答/回答池在第 4、8 批灌。

## 部署（重要，别踩坑）

**不要跑 `deploy.sh`**，这次 nginx 一个字不用改，端口不能漂。照 `README.md` 第二节：
停 Halo → 只 `docker compose up -d --build api` → 验活 → 开 Halo。
客户端推 GitHub → Actions 出 APK（建议 tag `v0.2.0`）。

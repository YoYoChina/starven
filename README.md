# 星湾 App

> 官网 `m.starven.cn` 的移动延伸 · 同频伙伴的数字底座
> 本仓库是 **P0 可运行骨架**：Flutter 客户端能打出 APK，Go 后端能在服务器上跑起来。

```
starven-app/
├── .github/workflows/build-apk.yml   # push main 或打 v* tag → 自动出 APK
├── scripts/prepare_android.py        # 补 Android 权限与签名配置
├── client/                           # Flutter App（只提交 lib/ 与 pubspec.yaml）
│   ├── pubspec.yaml
│   └── lib/
│       ├── main.dart / main_shell.dart
│       ├── config.dart               # 服务器地址，dart-define 可覆盖
│       ├── theme.dart / glass.dart   # 流体玻璃 UI
│       ├── api.dart / state.dart     # HTTP + WebSocket + 本地状态
│       ├── login_page.dart
│       ├── pulse_page.dart           # 今日一问 + 同频 + 接住
│       ├── chat_page.dart            # 群聊
│       └── profile_page.dart         # 流星号 / 提醒开关 / BYOK
└── server/                           # Go 后端（放服务器）
    ├── cmd/starven/main.go
    ├── internal/
    │   ├── config/  db/(schema.sql)  app/
    │   └── app/  server.go http.go auth.go ws.go hub.go
    │             pulse.go notify.go file.go router.go
    ├── Dockerfile
    ├── docker-compose.yml            # postgres + redis + minio + api
    ├── .env.example
    └── nginx/starven-locations.conf  # 粘进现有 Halo 站点的反代片段
```

---

## 一、服务器上跑后端（约 5 分钟）

前置：服务器已装 `docker` + `docker compose`，`m.starven.cn` 的 Nginx 正在托管 Halo。

```bash
# 1. 上传 server/ 目录到服务器，例如 /opt/starven
cd /opt/starven/server
cp .env.example .env
vi .env        # 必改 JWT_SECRET；其余按环境微调

# 2. 起服务（数据库会自动建表 + 建默认小圈会话）
docker compose up -d --build
docker compose logs -f api

# 3. 把 nginx/starven-locations.conf 的 3 个 location 粘进现有
#    m.starven.cn 的 server{} 块，放在 location / 之前
nginx -t && nginx -s reload

# 4. 验活
curl https://m.starven.cn/api/health
```

**关键点**：不新增子域、不动备案、不动 Halo。`/` `/archives` `/s/...` 继续回官网，`/api` `/ws` 分流到 `127.0.0.1:8080`。App 挂了官网照常访问。

> 不用 Docker 也行：本机装 Go 1.22+ 与 PostgreSQL/Redis/MinIO，改 `.env` 里的地址为 `127.0.0.1`，然后 `cd server && go mod tidy && go run ./cmd/starven`。

### 改单文件上传上限（不用重启）
```bash
docker exec -it <redis容器名> redis-cli SET cfg:max_single_file_mb 100
```
60 秒内生效，客户端上传前会先问 `/api/files/quota`。

---

## 二、GitHub 出 APK

1. 把整个 `starven-app/` 推到 GitHub 仓库（**不要提交 `.env`**，已在 `.gitignore`）
2. `push main` → Actions 自动构建，产物在 Artifacts 里叫 `starven-apk`
3. 打 tag `v0.1.0` → 自动挂到 Release，下载 `app-release.apk` 直接装

CI 里 `flutter create --platforms=android` 会补齐平台壳，所以仓库不用提交 `android/` 目录，避免和不同 Flutter 版本的模板打架。`prepare_android.py` 会补 `INTERNET` 权限并让 release 复用 debug 签名 —— **没有 keystore 也能装**。

要换后端地址：Actions → Run workflow → 填 `server_base`，或直接改 `client/lib/config.dart` 的默认值。

### 正式签名（想上架时再做）
生成 keystore 后，在仓库 Settings → Secrets 加 `ANDROID_KEYSTORE_BASE64` / `ANDROID_KEY_PASSWORD` / `ANDROID_ALIAS`，再在 workflow 里把 `signingConfig signingConfigs.debug` 换成正式的 `signingConfigs.release`。内测阶段不需要。

---

## 三、本地跑 Flutter

需要 **Flutter ≥ 3.27**（代码用了 `Color.withValues`）。

```bash
cd client
# 第一次生成平台壳（已有 lib/ 不会被覆盖；CI 里走临时目录方案更保险）
flutter create --platforms=android --org cn.starven --project-name starven .
python3 ../scripts/prepare_android.py
flutter pub get
flutter run --dart-define=STARVEN_BASE=http://192.168.x.x:8080
```

真机调试用局域网地址时，`AndroidManifest` 已开 `usesCleartextTraffic`，可直接连 http。

---

## 四、API 一览

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/health` | 健康检查 |
| POST | `/api/auth/register` | 注册，生成 `SV-XXXXXX` 流星号 |
| POST | `/api/auth/login` | 流星号或昵称 + 密码 |
| POST | `/api/auth/refresh` | 续期 |
| GET/PATCH | `/api/me` | 资料 / 改昵称 |
| GET/PATCH | `/api/me/notify` | 同频提醒开关与每日上限 |
| GET | `/api/users/search?q=` | 找人 |
| GET | `/api/conversations` | 我的会话 |
| GET | `/api/conversations/{id}/messages` | 最近 100 条 |
| GET | `/ws?token=` | 长连接（msg / ping / same / reply 帧） |
| GET | `/api/pulse/today` | 今日一问（官方题兜底，永不空白） |
| POST | `/api/pulse/answer` | 点 A/B，返回分布与同频数 |
| GET | `/api/pulse/answers?q_id=` | 带一句话的答案流 |
| POST | `/api/pulse/cheer` | 「接住」→ 推「有人接住了你的话」 |
| GET | `/api/files/quota` | 当前单文件上限 |
| POST | `/api/files/ticket` | 秒传判定 / 预签名 PUT 票据 |
| POST | `/api/files/complete` | 直传完成后写元数据 |
| GET | `/api/files/{id}` | 只读预签名下载链接 |

`/api/community/*` `/api/repos/*` `/api/rtc/*` `/api/activities/*` `/api/circles/*` `/api/friends/*` `/api/ai/*` 目前返回 **501**，是明确的占位，不是坏了。

### 冒烟测试
```bash
curl -s -X POST https://m.starven.cn/api/auth/register \
  -H 'Content-Type: application/json' \
  -d '{"nickname":"测试伙伴","password":"123456"}'
```

---

## 五、两条架构硬约束（别改坏）

**1. 文件字节不进服务器内存**
`file.go` 只做鉴权 → 配额校验 → 签 15 分钟预签名 PUT → 写一行 `file_meta`。客户端直传 MinIO/COS；同 hash 秒传零字节；超大文件后续走 WebRTC DataChannel P2P。Nginx 对 `/api/` 设了 `client_max_body_size 1m`，就是防止有人误把文件塞进 JSON。
验收：把服务内存压到 256MB 传 2GB，内存曲线应该是平的。

**2. 提醒宁可少推，不可轰炸**
`notify.go` 是「被接住的感觉」唯一出口：同事件 24h 去重 → same 类每天 ≤2 / reply 类 ≤5 → 23:00–08:00 只入库不推送 → 用户可独立关闭。超上限的进 `notify_log` 留着以后做消息中心。

---

## 六、已实现 / 未实现（诚实清单）

**P0 已实现并可跑通**
- 注册登录、流星号（`SV-` 唯一、可自定义、冲突检测）、昵称改、JWT 续期
- 流体玻璃 UI（半透明取色模糊 + 漂移高光 + 玻璃底栏）
- 单/群会话 WebSocket 收发、seq 增量、断线历史补拉、默认「星湾小圈」
- 今日一问：官方 12 题按日兜底、点一下就答、答案分布、同频数
- 被回应：一句话 + 「接住」→ 实时推送「有人接住了你的话」
- 同频提醒：去重 / 频控 / 安静时段 / 独立开关
- 文件直传票据：秒传、配额热改、预签名上传下载
- GitHub Actions 自动出 APK；Docker 一键起后端；Nginx 同域反代片段

**本轮未实现（返回 501 或仅客户端本地存储）**
- 社区（酷安式）、开源仓库、语音通话、拍摄项目插件（躲猫猫）、好友/小圈子后台
- 多人语音 SFU、WebRTC P2P 文件、端到端加密、设备管理/二次验证/登录日志
- AI 接入目前只在客户端本地保存 BYOK 配置，服务端未做代理
- 官方兜底题库只有 12 题（设计是 60 题）
- `starven_id` 一年改一次 + 旧号 30 天保护（表已建，接口未接）

---

## 七、上线前必做

- [ ] `.env` 里 `JWT_SECRET` 换成 `openssl rand -hex 32`
- [ ] 改数据库/Redis/MinIO 默认密码，MinIO 控制台 9001 不要公网暴露
- [ ] `server/internal/app/ws.go` 的 `CheckOrigin` 从 `true` 改成校验来源
- [ ] 补齐隐私政策、注销与数据导出入口（沿用苏ICP备2026088607号-1 主体）
- [ ] 社区/群聊开内容审核（先审后放开关）
- [ ] 正式签名 keystore

---

## 八、下一轮可以接着补

1. 完整 DDL 注释版 + 索引优化 + 迁移工具
2. API 逐条入参/出参/错误码文档 + WebSocket 帧协议表
3. 社区模块（酷安式设备圈层、长评、话题、Halo 文章镜像）
4. 开源仓库模块（配额后台、Release、Issue）
5. 语音通话（LiveKit SFU 接入 + TURN 短凭据）
6. 躲猫猫插件完整状态机 + 裁判端 + Halo 公告联动
7. 小圈子与好友关系接口、5–8 人邀请码运营 SOP
8. 官方兜底题库补到 60 题
9. 文件传输补 WebRTC DataChannel P2P 与断点续传客户端实现
10. 设备管理、TOTP 二次验证、登录日志

> 一轮写不完，按你需要的顺序接着发我就行。

---

*星湾工作室 · 我们不止是工作，更是同频伙伴的聚集地*

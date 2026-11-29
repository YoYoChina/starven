# 流星 App

> 由「星湾」更名而来。第一版那套深灰黑 + 琥珀金流体玻璃 UI 原样沿用，只把大字换成「流星」，并给标题加了笔锋与流星轨迹线。
> 工程代号仍是 `starven`、Android 包名仍是 `cn.starven` —— **包名不能改**，改了老用户就无法覆盖升级，会变成装了一个新 App。

本仓库是 **第 3 批迭代版（P3）**：客户端 + 服务端同批更新。完整需求清单与分批计划见 `ROADMAP.md`，逐批改动见 `BATCH_1.md` / `BATCH_2.md` / `BATCH_3.md`。

```
starven-app/
├── .github/workflows/build-apk.yml   # push main 或打 v* tag → 自动出 APK
├── scripts/prepare_android.py        # 补权限 / 签名 / 桌面应用名「流星」
├── client/                           # Flutter App（只提交 lib/ 与 pubspec.yaml）
│   └── lib/
│       ├── brand.dart / scale.dart   # 品牌文案、笔锋标题、显示尺寸体系
│       ├── main.dart / main_shell.dart
│       ├── config.dart / theme.dart / glass.dart
│       ├── api.dart / state.dart     # HTTP 超时重试 + WS 指数退避重连
│       ├── login_page.dart / feed_page.dart / pulse_page.dart
│       ├── conversation_list_page.dart / chat_page.dart   # P2 会话
│       ├── media_upload.dart / emoji_panel.dart
│       ├── file_stream.dart / call_page.dart              # P2 文件流与通话
│       └── profile_page.dart
└── server/                           # Go 后端（放服务器）
    ├── internal/db/schema.sql        # 表结构（含 P1/P2 新增）
    ├── internal/db/seed_content.sql  # 官方种子内容池 120 条
    ├── internal/app/me.go            # 积分 / 签到 / 会员 / 流星号 30 天一改
    ├── internal/app/feed.go          # 动态流 / 也想要同款
    ├── internal/app/conversations.go # P2 会话 / 已读 / 撤回 / 破冰卡
    ├── internal/app/calls.go         # P2 通话房间与麦位
    ├── internal/app/stream.go        # P2 文件流内存转发（不落盘）
    └── internal/app/ws.go            # 多类型消息 + 文件流 + 通话信令
```

---

## 一、前两批累计落地

**第 1 批**
- 更名「流星」+ 笔锋字与流星轨迹线；显示大小默认 92%、80%–120% 可调
- 导航改 **聊天 / 动态 / 我**；动态页含运营话题位、今日一问入口、官方种子内容 120 条、也想要同款
- 断线自愈（HTTP 重试 + WS 指数退避重连 + 前后台补连 + 恢复补历史）
- 每条消息显示昵称、流星号 30 天一改、积分签到与两档会员兑换、头像与头像框

**第 2 批（本批）**
- 会话列表（群/私聊、未读、预览）、发起私聊、建群、拉人、群昵称、已读、撤回、引用回复
- 私聊破冰卡；图片 ≤5MB、emoji、长按语音消息（字节走预签名直传，不进 Go 后端）
- **在线实时传文件**：WS 分片转发、服务端不落盘不缓冲、任一方暂停即中断、双方继续才恢复
- 语音通话 / 多人语音房：房间 + 麦位 + 静音 + 挂断 + 信令转发
  ⚠️ 媒体传输层尚未接入，界面如实标注「信令已连接 · 媒体层待接入」，见 `BATCH_2.md`

**第 3 批（本批）**
- 积分完整化：签到 +10、连签 Streak、答题/发消息/同款/共创得积分，带每日上限防刷
- 会员两档权益真正生效：5/20/50MB 图片语音、8/16/32 语音房席位、专属头像框，30 天到期自动回落
- 新增「会员中心」页：三档对照、徽章墙、积分流水、兑换记录
- 轻度共创：动态页投票选下周主线 + 提名话题
- **修好出包**：见 `BATCH_3.md`，getter 笔误与录音插件冲突已解决；按住录音暂缓，语音改选音频文件发送

> 音乐播放器、实时定位与北斗、语音房直播态、桌面小组件、匿名破冰问答、关系时间线、搭子匹配、声纹标签、年度回顾等都在 `ROADMAP.md` 后续批次，不是忘了。

---

## 二、服务器升级（当前这套环境专用）

现有环境：nginx 在容器里，`/api/` `/ws` 已指向 `10.255.0.1:8081`，后端 healthy，Halo 正常运行。

**⚠️ 别再跑 `deploy.sh`**：它会重新探测端口（8080 被旧服务占、8081 被 api 占 → 漂到 8082）并触发不必要改动。这次 nginx 一个字都不用动。

```bash
# 1. 把本批文件覆盖到 /tmp/starven-app（.env 不要覆盖、不要删）
cd /tmp/starven-app

# 2. 先停 Halo 腾内存（1.8G 无 swap，编译峰值需要空间）
docker stop -t 5 halo

# 3. 只重编 api；源码变了，约 100 秒，别 Ctrl+C
cd /tmp/starven-app/server && docker compose up -d --build api 2>&1 | tail -8

# 4. 起来后恢复 Halo
sleep 10
curl -sS -m5 http://10.255.0.1:8081/api/health; echo
docker start halo
docker compose ps --format 'table {{.Name}}\t{{.Status}}'
```

启动时会自动：建 P1 新表、把老库里「星湾小圈」改名「流星圈」、建官方编辑部账号、灌 120 条种子内容、建运营话题位。都是幂等的，重复跑不会重复灌。

验活：
```bash
curl -sS https://m.starven.cn/api/health      # {"ok":true,"service":"starven"}
curl -sS https://m.starven.cn/api/feed | head -c 200   # 有内容就说明种子进去了
```

---

## 三、出 APK

1. 把整个 `starven-app/` 推到 GitHub（**不要提交 `.env`**，已在 `.gitignore`）
2. `push main` → Actions 自动构建，产物 `starven-apk`
3. 打 tag `v0.4.0` → 自动挂 Release，下载 `app-release.apk` 直接覆盖安装

CI 里 `flutter create --platforms=android` 生成平台壳，`prepare_android.py` 补 `INTERNET` / 录音 / 选图权限、minSdk 23、release 复用 debug 签名，并把桌面名设为「流星」。
包名 `cn.starven` 与工程名保持不变，每批都是**覆盖升级**，不用卸载旧版。

---

## 四、API 新增（本批）

| 方法 | 路径 | 说明 |
|---|---|---|
| GET | `/api/me/points` | 积分 / 会员档位 / 今日签到 / 下次改号日期 |
| POST | `/api/me/checkin` | 每日签到 +10 |
| POST | `/api/me/member/redeem` | 积分兑 `basic` / `pro` |
| PATCH | `/api/me/starven-id` | 改流星号，30 天冷却 |
| GET | `/api/feed?limit=40` | 运营话题 + 种子动态流 |
| POST | `/api/feed/same` | 「也想要同款」 |
| POST | `/api/conversations` | 发起私聊 / 建群（私聊幂等） |
| POST | `/api/conversations/{id}/members` | 拉人进群 |
| PATCH | `/api/conversations/{id}/nick` | 群昵称 |
| POST | `/api/conversations/{id}/read` | 标记已读 |
| POST | `/api/messages/recall` | 撤回自己的消息 |
| GET | `/api/icebreakers?conv_id=` | 第一次私聊的 3 张破冰卡 |
| POST | `/api/calls` | 发起语音通话 / 多人房 |
| GET | `/api/calls/{id}` | 房间状态与麦位 |
| POST | `/api/calls/{id}/join` `/leave` `/mute` | 进出与静音 |
| GET | `/ws?token=` | `hello` / `msg` / `file_*` / `call_*` / `typing` 帧 |

> `/api/rtc/*` 仍是 501 占位，通话接口走 `/calls`，不冲突。

---

## 五、上线前必做（没变）

- `.env` 的 `JWT_SECRET` 用 `openssl rand -hex 32`
- 改数据库/Redis/MinIO 默认密码，MinIO 控制台 9001 不公网暴露
- `ws.go` 的 `CheckOrigin` 从 `true` 改成校验来源
- 正式签名 keystore、隐私政策、内容审核
- 之前在对话里露过的 GitHub token 换一枚

---

*流星 · 我们不止是工作，更是同频伙伴的聚集地*

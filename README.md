# 流星 App

> 由「星湾」更名而来。第一版那套深灰黑 + 琥珀金流体玻璃 UI 原样沿用，只把大字换成「流星」，并给标题加了笔锋与流星轨迹线。
> 工程代号仍是 `starven`、Android 包名仍是 `cn.starven` —— **包名不能改**，改了老用户就无法覆盖升级，会变成装了一个新 App。

本仓库是 **第一批迭代版（P1）**：客户端 + 服务端同批更新，完整需求清单与分批计划见 `ROADMAP.md`，本批改动与部署见 `BATCH_1.md`。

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
│       ├── chat_page.dart / profile_page.dart
│       └── ...
└── server/                           # Go 后端（放服务器）
    ├── internal/db/schema.sql        # 表结构（含 P1 新增）
    ├── internal/db/seed_content.sql  # 官方种子内容池 120 条
    ├── internal/app/me.go            # 积分 / 签到 / 会员 / 流星号 30 天一改
    ├── internal/app/feed.go          # 动态流 / 也想要同款
    └── ...
```

---

## 一、本批已经落地的

- **更名**：App 名、标题、按钮、默认会话「流星圈」、日志、题库、桌面图标文案全部改完
- **笔锋字 + 流星线**：不引入外部字体资源，走楷体/宋体回退链 + 自绘轨迹，离线可用
- **显示大小**：默认从 100% 收到 **92%**，「我 → 显示大小」里 80%–120% 实时调，字体与图标一起缩放
- **导航重构**：主导航改成 **聊天 / 动态 / 我**；今日一问收进动态页顶部运营位，不隐蔽
- **动态页**：固定 1 个本周主线运营话题 + 今日一问入口 + 官方种子内容池 120 条 + 「也想要同款」轻回应
- **断线修复**：HTTP 超时重试一次、非 JSON 响应明确报错、WebSocket 指数退避自动重连、前后台切换立刻补连、恢复后自动补拉历史 —— 不用再杀掉重进
- **每条消息显示昵称**（自己那条标「我 ·」）
- **流星号 30 天改一次**：含旧号 30 天保护期
- **积分与会员**：每日签到 +10，积分兑换基础会员 300 / 高级会员 900（30 天），积分流水可查
- **我的自定义**：头像 emoji、头像框（流金/月白/青岚/绯樱/无框），本地持久化

> 音乐播放器、语音房、实时定位、多人语音、在线实时传文件、桌面小组件等都在 `ROADMAP.md` 里排了批次，不是忘了。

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
3. 打 tag `v0.2.0` → 自动挂 Release，下载 `app-release.apk` 直接覆盖安装

CI 里 `flutter create --platforms=android` 生成平台壳，`prepare_android.py` 补 `INTERNET` 权限、release 复用 debug 签名、并把桌面名设为「流星」。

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
| GET | `/ws?token=` | 新增 `hello` 帧，连上即在线 |

---

## 五、上线前必做（没变）

- `.env` 的 `JWT_SECRET` 用 `openssl rand -hex 32`
- 改数据库/Redis/MinIO 默认密码，MinIO 控制台 9001 不公网暴露
- `ws.go` 的 `CheckOrigin` 从 `true` 改成校验来源
- 正式签名 keystore、隐私政策、内容审核
- 之前在对话里露过的 GitHub token 换一枚

---

*流星 · 我们不止是工作，更是同频伙伴的聚集地*

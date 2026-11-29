# 第 3 批交付说明 · 积分与会员完整化 + 修好出包

> 基于第 2 批（`c2651ae`）增量改，UI 仍是那套深灰黑 + 琥珀金流体玻璃。
> 包名 `cn.starven` 不变，versionCode 递增，**覆盖安装即可**。
> 本批顺带把第 2 批「推了代码但 APK 没出来」的欠账结掉了。

## 先说最要紧的：出包失败已修复，v0.4.0 已成功出包 ✅

第 2 批推上去后 Actions 连续红了很久。我让 CI 在失败时把完整日志落到 `ci-logs` 分支，一轮轮读到真实报错，前后共修了四层：

1. **`call_page.dart:28` 笔误**：`String get label => '…'` 写成了 `= '…'`。
2. **`record` 录音插件多平台包冲突**：`record_linux 0.7.2` 与 `record_platform_interface 1.6.0` 的 `startStream` / `hasPermission` 签名对不上，直接编译失败。
   → 撤下 `record`，语音消息改成「从手机选音频文件发送（≤5MB，走预签名直传）」，能发能播；**按住录音暂时撤下**，第 5 批接语音 SDK 时恢复。这是本版唯一的功能降级。
3. **Gradle AAR metadata**：新版 `flutter_plugin_android_lifecycle` 要求 compileSdk 36，而 `file_picker` 插件自身写死 34，`:file_picker:checkReleaseAarMetadata` 拒编。
   → `prepare_android.py` 统一把 app 与 pub-cache 里所有插件的 compileSdk 提到 36；期间试过在根 `build.gradle.kts` 注入 `subprojects.afterEvaluate`，被新版 Gradle 拒绝（"project is already evaluated"），已移除。
4. **真正的根因（最隐蔽的一层）**：`Patch Android config` 这个步骤跑在 `Pub get` **之前**。插件的 `build.gradle` 是 pub get 时才从 pub.dev 解压进 pub-cache 的，补丁每次都改了个空气，所以第 3 层怎么改都还是报 android-34。
   → **把顺序倒过来**：先 `Pub get`，再打补丁，并显式把 `flutter pub cache dir` 传给脚本，保证改的就是刚下载的那些插件；另加 `--verify` 步骤把每个插件的 compileSdk 打印出来，可核对。

**结果**：`v0.4.0` 的 main 与 tag 两次构建均为 **success**，Release 里已挂 `app-release.apk`（约 53 MB）。
下载：https://github.com/YoYoChina/starven/releases/tag/v0.4.0

另外给 workflow 加了 `paths-ignore`（`**.md` / `ci-logs/**`），以后只改文档不会再白跑一次 4 分钟的构建。

## 第 3 批做了什么（积分与会员，你说很重要的一块）

**积分获取完整化**
- 每日签到 +10、连续签到 Streak 统计（今天没签但昨天签了仍显示已连续天数）
- 答今日一问 +2、发消息 +1（每天最多 10 条计分）、也想要同款 +1（每天最多 5 次）
- 参与话题共创 +2 / 提名话题 +3
- 所有发放走统一 `grantPoints`，带同类行为每日次数上限防刷屏
- 积分流水页（最近 60 条）

**会员两档权益真正差异化**
- 普通：图片语音 5MB、语音房 8 席、基础头像框
- 基础会员 300 积分：20MB、16 席、月白头像框
- 高级会员 900 积分：50MB、32 席、全部头像框
- 服务端在 WebSocket 消息校验里按档位放开上限，**客户端改不改都绕不过去**
- 30 天到期自动回落 free，不用定时任务；兑换写 `member_history`，有记录可查

**会员中心新页**（「我 → 会员中心」进入）
- 积分卡、连签火苗、签到按钮
- 三档权益对照 + 一键兑换
- 身份徽章墙：话题达人 / 活跃搭子 / 种子作者 / 同频星人 / 连签达人，按行为自然获得，**不售卖**
- 积分流水、兑换记录、到期时间

**轻度共创**
- 动态页「下周主线你来定」：4 个候选话题投票、实时票数条、可改票
- 提名自己关心的话题，每周票数最高的候选会成为下周运营位

## 如实说明：本批没做的

- **桌面小组件**：需要原生 AppWidget（Kotlin + layout + `home_widget` 通道），而这一轮优先级是「先把 APK 出出来」，怕再引入编译风险，挪到**第 4 批**专项做。`ROADMAP.md` 已改。
- 会员支付、权益里「动态置顶」、年度/月度回顾、内容合集，仍在后续批次。
- 语音通话的媒体传输层仍未接入（界面如实标注「信令已连接 · 媒体层待接入」）。

## 改动文件

**新增**
- `client/lib/member_page.dart`
- `server/internal/app/points_extra.go`
- `BATCH_3.md`

**改动**
- `client/lib/call_page.dart`（修 getter 语法）
- `client/lib/chat_page.dart`（撤录音插件、语音改选文件、附件菜单加语音）
- `client/lib/profile_page.dart`（会员中心入口）
- `client/lib/feed_page.dart`（话题共创投票卡）
- `client/pubspec.yaml`（0.4.0、移除 record）
- `server/internal/app/me.go`（积分概览增强、兑换写历史）
- `server/internal/app/ws.go`（按档位放开媒体上限、发消息计分、修图片校验字段）
- `server/internal/app/feed.go` `pulse.go`（互动计分）
- `server/internal/app/router.go`（7 个新路由）
- `server/internal/db/schema.sql`（P3 五张表）、`db.go`（话题候选）
- `.github/workflows/build-apk.yml`（失败日志落 ci-logs 分支）
- `README.md` / `ROADMAP.md`

> 顺带修了一个第 2 批的真 bug：服务端校验图片/语音时看的是 `payload["url"]`，客户端发的却是 `file_id`，导致图片消息发不出去。现在统一为 `file_id`。

## 验证清单

- [ ] Actions `v0.4.0` 构建 **success**，Release 里能下到 `app-release.apk`
- [ ] 覆盖安装，旧账号直接登录，聊天记录还在
- [ ] 「我 → 会员中心」能看到积分、连签、三档权益、徽章、流水
- [ ] 签到 +10，答一题 +2，发消息 +1（超过 10 条不再加）
- [ ] 积分够时兑换成功，会员中心显示「当前实际权益 20MB / 16 席」
- [ ] 动态页出现「下周主线你来定」，投票后票数变化，能提名
- [ ] `+ → 发语音文件` 选一个 m4a 能发出并播放
- [ ] `+ → 实时传文件`、图片、撤回、引用、通话房间仍正常

## 部署（跟前两批一样，别跑 deploy.sh）

```bash
cd /tmp/starven-app
# 用本批文件覆盖（别覆盖/删 .env）
docker stop -t 5 halo
cd server && docker compose up -d --build api 2>&1 | tail -8
sleep 10
curl -sS -m5 http://10.255.0.1:8081/api/health; echo
docker start halo
```

启动时自动建 P3 新表、灌话题候选，幂等，不动老数据。nginx 一个字不用改。

## 验证说明

沙盒没有 Go / Flutter 工具链，本地做了静态检查（20 个 Dart 文件引用完整、7 个新 handler 定义+注册齐全、getter 语法、括号平衡、品牌残留、脏文件），并用假 pub-cache 目录实测了 compileSdk 补丁能正确把 34/35 改成 36 且不动 minSdk。

**最终编译与出包由 GitHub Actions 实测通过**：`v0.4.0` 两次构建 success，APK 已挂在 Release。
服务端 Go 代码仍需在服务器上 `docker compose up -d --build api` 才算真正部署，沙盒里没有实编译 Go。

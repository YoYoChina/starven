# 第 2 批交付说明 · 聊天能力

> 基于第 1 批（`d575ac7`）增量改，UI 仍是那套深灰黑 + 琥珀金流体玻璃。
> 包名 `cn.starven`、`versionCode` 递增，**覆盖安装即可，不用卸载旧版**。

## 本批做了什么

**会话（参照微信）**
- 新增会话列表页：群/私聊图标、最后一条预览、未读红点、下拉刷新、WS 新消息自动刷新
- 右上角 `+` 发起私聊（搜流星号/昵称，两人之间幂等，不会建出一堆空会话）或建群（勾人 + 群名）
- 拉人进群、群昵称、进会话自动标记已读
- 长按消息：引用回复、撤回自己的消息（服务端广播，双方同步变「消息已撤回」）
- 第一次私聊给 3 张可点破冰卡，避免尬在「在吗」

**消息类型**
- 图片 ≤5MB：相册/拍照 → 预签名直传，**字节不经过 Go 后端**（复用第一版票据机制，秒传命中零字节）
- emoji 面板：内置 40 个，纯 Dart，不引字体资源，离线可用
- 语音消息：输入框长按录音、松开发送、点击播放（AAC / 5MB 上限）
- 每条消息都带昵称（沿用第 1 批）

**在线实时传文件**
- `+ → 实时传文件`：48KB 分片经 WebSocket 直接转发
- **服务端不写磁盘、不写数据库、不缓冲分片**，内存里只留一份元数据（谁发给谁、文件名、成员列表）
- **任一方暂停 → 立刻停止转发并丢弃后续分片**；双方都点「继续」才恢复；取消/完成/2 分钟无活动自动清掉
- 接收方只在自己手机内存里拼，完成后落到本地临时目录，聊天记录里不留文件副本

**语音通话 / 多人语音房**
- 会话右上角电话按钮 → 建房间 → 麦位网格、静音、挂断、成员进出广播
- 群聊自动走多人房；1v1 走语音房
- WS 信令转发（offer/answer/ICE 可透传），`CallTransport` 抽象层已留好

## 诚实说明（重要）

**本批的通话只有「房间 + 麦位 + 信令」，没有真实音频编解码传输。**
界面上会明确写「信令已连接 · 媒体层待接入」，不假装在通话。真正的出声需要接
LiveKit / TRTC / 自建 WebRTC + TURN，排在 `ROADMAP.md` 第 5 批；接的时候只换
`CallTransport` 的一个实现类，房间逻辑和 UI 都不用动。

其余没做的（都在路线图里）：实时定位共享与北斗、音乐播放器、语音房直播态、
桌面小组件、匿名破冰问答、关系时间线、搭子匹配、声纹标签、年度回顾、会员权益差异化。

## 改动文件

**新增**
- `client/lib/conversation_list_page.dart` `chat_page.dart`（重写）
- `client/lib/media_upload.dart` `emoji_panel.dart` `file_stream.dart` `call_page.dart`
- `server/internal/app/conversations.go` `calls.go` `stream.go`
- `BATCH_2.md`

**改动**
- `client/lib/main_shell.dart`（聊天 tab → 会话列表）、`pubspec.yaml`（0.3.0 + 6 个依赖）
- `scripts/prepare_android.py`（录音/选图权限、minSdk 23）
- `server/internal/app/ws.go`（重写：多类型消息 + 文件流 + 通话信令 + 读上限 512KB）
- `server/internal/app/auth.go`（会话列表增强、历史返回完整 payload）
- `server/internal/app/router.go`（11 个新路由）
- `server/internal/db/schema.sql`（P2 字段与 3 张表）
- `README.md` / `ROADMAP.md`

## 验证清单

- [ ] 覆盖安装新版 APK，旧账号直接登录，聊天记录还在
- [ ] 聊天 tab 是会话列表，右上角 `+` 能搜到另一个号并发起私聊
- [ ] 发文字/emoji/图片/长按语音，每条都显示昵称
- [ ] 长按消息能引用、能撤回，另一端同步变化
- [ ] `+ → 实时传文件` 传个几 MB 的文件，接收方进度条走完并提示存到手机
- [ ] 传输中任一方点暂停，两端都停；两端都点继续才恢复
- [ ] 电话按钮能进通话页，麦位/静音/挂断有反应（**此时还没有声音，属预期**）
- [ ] `curl https://m.starven.cn/api/health` 仍是 `"service":"starven"`

## 部署（跟第 1 批一样，别跑 deploy.sh）

```bash
# 1. 把本批文件覆盖到 /tmp/starven-app（别覆盖/删 .env）
cd /tmp/starven-app
docker stop -t 5 halo
cd server && docker compose up -d --build api 2>&1 | tail -8
sleep 10
curl -sS -m5 http://10.255.0.1:8081/api/health; echo
docker start halo
```

启动时自动建 P2 新表、新字段，幂等，不动老数据。nginx 一个字不用改。

客户端已由我推到 GitHub `YoYoChina/starven`，tag `v0.3.0` 触发 Actions 出 APK 并挂 Release。

## 沙盒限制

沙盒里没有 Go / Flutter 工具链，本批做了静态检查（19 个 Dart 文件引用完整、
11 个 handler 定义+注册齐全、括号平衡、品牌残留、schema 分号、依赖清单），
**没有实编译**。Actions 或服务器编译如有红字，整段贴我，我改完重推。

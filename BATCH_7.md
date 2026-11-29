# 第 7 批 · 真实语音通话（v0.7.1）

## 这一批解决了什么
第 2 批留下的 `CallTransport` 是「只走信令、不传声音」的空壳，界面如实写着
「媒体层待接入」。本批把它换成自建 **LiveKit SFU**：

- 服务端 `POST /api/rtc/token`：校验房间归属后签发 LiveKit JWT（HS256）
- `server/livekit.yaml` + Compose `livekit` 服务：单节点 SFU，UDP 50000-50100
- nginx `location = /rtc`：把 wss://m.starven.cn/rtc 反代到容器 7880
- 客户端 `LiveKitTransport`：`Room.connect` → 启用麦克风推流 → WebRTC 自动播放远端音频
- 1v1 语音通话、群聊多人语音、语音房共用同一套房间与麦位逻辑，UI 不变

## 为什么选自建而不接声网 / TRTC
不需要注册第三方账号、不需要 AppID/密钥、群聊多人天然由 SFU 扇出。
代价是服务器要放行 UDP 端口段（见更新命令文档）。

## 部署必读
1. 阿里云 ECS 安全组 **入方向放行 UDP 50000-50100**（不放行能进房但听不到声音）
2. 可选 TCP 7881 作为弱网兜底
3. `.env` 不配置也能跑：默认值与 `livekit.yaml` 的 keys 一致
4. 公网 IP 由 STUN 自动探测；服务器能访问阿里云元数据时会写入 `node_ip` 覆盖

## 仍欠（第 8 批）
- 按住录语音消息（`record` 插件与 LiveKit 音频会话共存需单独调）
- 语音房列表接媒体（当前房间/麦位可进，音频走第 8 批统一接）
- 桌面小组件真数据刷新
- 音乐平台真源播放（需开放平台资质）

## 已知边界
- 别再跑 `deploy.sh`：会重探端口把 `.env` 改到 8082
- 重启后端只用 `docker compose up -d api`；SFU 用 `docker compose up -d livekit`

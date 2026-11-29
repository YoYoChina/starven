package app

import (
	"context"
	"encoding/json"
	"log"
	"net/http"
	"strings"
	"sync"
	"time"

	"github.com/gorilla/websocket"
	"github.com/jackc/pgx/v5"
)

var upgrader = websocket.Upgrader{
	ReadBufferSize:  1024,
	WriteBufferSize: 1024,
	// 内测允许任意来源；上线前改成校验 m.starven.cn / App 包名
	CheckOrigin: func(r *http.Request) bool { return true },
}

var validMessageTypes = map[string]bool{
	"text": true, "image": true, "voice": true, "file": true,
}

// 免费 5MB / 基础 20MB / 高级 50MB；字节始终不进服务器
const defaultMediaBytes = 5 << 20

type Client struct {
	s      *Server
	userID string
	conn   *websocket.Conn
	send   chan []byte
	once   sync.Once
}

func (c *Client) shutdown() {
	c.once.Do(func() { close(c.send) })
}

func (s *Server) handleWS(w http.ResponseWriter, r *http.Request) {
	tok := r.URL.Query().Get("token")
	uid, err := s.parseToken(tok, "access")
	if err != nil {
		writeErr(w, http.StatusUnauthorized, err.Error())
		return
	}
	conn, err := upgrader.Upgrade(w, r, nil)
	if err != nil {
		return
	}
	c := &Client{s: s, userID: uid, conn: conn, send: make(chan []byte, 256)}
	s.Hub.Add(c)
	// 立刻告知客户端「已连上」，否则 App 要等 25 秒心跳才敢发消息
	c.send <- []byte(`{"t":"hello","service":"starven"}`)
	go c.writePump()
	c.readPump()
}

func (c *Client) writePump() {
	ticker := time.NewTicker(20 * time.Second)
	defer func() {
		ticker.Stop()
		c.s.Hub.Remove(c)
		_ = c.conn.Close()
	}()
	for {
		select {
		case b, ok := <-c.send:
			_ = c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if !ok {
				_ = c.conn.WriteMessage(websocket.CloseMessage, []byte{})
				return
			}
			if err := c.conn.WriteMessage(websocket.TextMessage, b); err != nil {
				return
			}
		case <-ticker.C:
			_ = c.conn.SetWriteDeadline(time.Now().Add(10 * time.Second))
			if err := c.conn.WriteMessage(websocket.PingMessage, nil); err != nil {
				return
			}
		}
	}
}

func (c *Client) readPump() {
	defer c.shutdown()
	// 分片 48KB → base64 约 64KB；留足余量但挡住异常大帧
	c.conn.SetReadLimit(512 << 10)
	_ = c.conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	c.conn.SetPongHandler(func(string) error {
		return c.conn.SetReadDeadline(time.Now().Add(90 * time.Second))
	})
	for {
		_, raw, err := c.conn.ReadMessage()
		if err != nil {
			return
		}
		var f map[string]any
		if json.Unmarshal(raw, &f) != nil {
			continue
		}
		switch f["t"] {
		case "ping":
			c.push(map[string]any{"t": "pong"})
		case "msg":
			c.onMessage(f)
		case "typing":
			c.onTyping(f)
		case "file_open":
			c.onFileOpen(f)
		case "file_chunk":
			c.onFileChunk(f)
		case "file_pause":
			c.onFilePause(f)
		case "file_resume":
			c.onFileResume(f)
		case "file_cancel", "file_done":
			kind, _ := f["t"].(string)
			c.onFileEnd(f, kind)
		case "call_signal":
			c.onCallSignal(f)
		case "call_hangup":
			c.onCallHangup(f)
		}
	}
}

func (c *Client) push(frame map[string]any) {
	b, err := json.Marshal(frame)
	if err == nil {
		select {
		case c.send <- b:
		default:
		}
	}
}

// ── 聊天消息：text / image / voice / file，支持引用回复 ──────
func (c *Client) onMessage(f map[string]any) {
	s := c.s
	convID, _ := f["conv_id"].(string)
	if convID == "" {
		return
	}
	// 用独立 context，避免 WebSocket 连接关闭时把落库事务连带取消
	ctx := context.Background()

	mtype := "text"
	if v, ok := f["type"].(string); ok && validMessageTypes[v] {
		mtype = v
	}
	payload := map[string]any{}
	if p, ok := f["payload"].(map[string]any); ok {
		for k, v := range p {
			payload[k] = v
		}
	}
	if ct, ok := f["content"].(string); ok {
		ct = strings.TrimSpace(ct)
		if mtype == "text" && (ct == "" || len(ct) > 4000) {
			return
		}
		payload["content"] = ct
	}
	if mtype == "image" || mtype == "voice" {
		sz, ok := payload["size"].(float64)
		capBytes := s.mediaCapFor(ctx, c.userID)
		if capBytes <= 0 {
			capBytes = defaultMediaBytes
		}
		if !ok || sz <= 0 || int64(sz) > capBytes {
			return
		}
		if fid, _ := payload["file_id"].(string); fid == "" {
			return
		}
	}
	content, _ := payload["content"].(string)
	if content == "" && mtype != "file" {
		return
	}

	var replyTo int64
	if v, ok := f["reply_to"].(float64); ok {
		replyTo = int64(v)
	}
	fileID, _ := f["file_id"].(string)

	var member int
	if err := s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM conv_members WHERE conv_id=$1 AND user_id=$2`,
		convID, c.userID).Scan(&member); err != nil || member == 0 {
		return
	}

	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var seq int64
	if err := tx.QueryRow(ctx, `
		UPDATE conversations SET last_seq = last_seq + 1
		WHERE id=$1 RETURNING last_seq`, convID).Scan(&seq); err != nil {
		return
	}
	payloadBytes, _ := json.Marshal(payload)
	if _, err := tx.Exec(ctx, `
		INSERT INTO messages (conv_id, seq, sender, type, payload, reply_to, file_id)
		VALUES ($1,$2,$3,$4,$5::jsonb, NULLIF($6::bigint,0), $7)`,
		convID, seq, c.userID, mtype, string(payloadBytes), replyTo, fileID); err != nil {
		return
	}
	if err := tx.Commit(ctx); err != nil {
		return
	}
	// 互动得积分：每天最多 10 条计分，防刷屏
	if _, ok := s.grantPoints(ctx, c.userID, 1, "发消息", "msg", 10); ok {
		s.Hub.Push(c.userID, map[string]any{
			"t": "points_changed", "delta": 1, "reason": "发消息",
		})
	}

	var nick string
	if err := s.Pool.QueryRow(ctx, `SELECT nickname FROM users WHERE id=$1`,
		c.userID).Scan(&nick); err != nil && err != pgx.ErrNoRows {
		log.Printf("查昵称: %v", err)
	}
	avatar := s.userAvatarURL(ctx, c.userID)

	s.broadcastConv(ctx, convID, map[string]any{
		"t": "msg", "conv_id": convID, "seq": seq,
		"sender": c.userID, "sender_name": nick, "sender_avatar": avatar,
		"type": mtype, "payload": payload, "content": content,
		"reply_to": replyTo, "file_id": fileID,
		"created_at": time.Now().Format(time.RFC3339),
	}, "")
}

func (c *Client) onTyping(f map[string]any) {
	convID, _ := f["conv_id"].(string)
	if convID == "" {
		return
	}
	ctx := context.Background()
	if !c.s.inConv(ctx, convID, c.userID) {
		return
	}
	c.s.broadcastConv(ctx, convID, map[string]any{
		"t": "typing", "conv_id": convID, "user_id": c.userID,
	}, c.userID)
}

// ── 实时在线传文件：字节只经内存转发，不落盘不落库 ───────────
func (c *Client) onFileOpen(f map[string]any) {
	tid, _ := f["transfer_id"].(string)
	convID, _ := f["conv_id"].(string)
	name, _ := f["name"].(string)
	mime, _ := f["mime"].(string)
	size, _ := f["size"].(float64)
	if tid == "" || convID == "" || name == "" || size <= 0 {
		return
	}
	ctx := context.Background()
	if !c.s.inConv(ctx, convID, c.userID) {
		return
	}
	rows, err := c.s.Pool.Query(ctx,
		`SELECT user_id::text FROM conv_members WHERE conv_id=$1 AND user_id<>$2`,
		convID, c.userID)
	if err != nil {
		return
	}
	receivers := []string{}
	for rows.Next() {
		var u string
		if rows.Scan(&u) == nil {
			receivers = append(receivers, u)
		}
	}
	rows.Close()
	_ = fileStreams.open(tid, c.userID, convID, name, mime, int64(size), receivers)
	c.s.Hub.Broadcast(receivers, map[string]any{
		"t": "file_open", "transfer_id": tid, "conv_id": convID,
		"name": name, "mime": mime, "size": int64(size), "from": c.userID,
	})
}

func (c *Client) onFileChunk(f map[string]any) {
	tid, _ := f["transfer_id"].(string)
	data, _ := f["data"].(string) // base64，服务端不解码
	if tid == "" || data == "" || len(data) > 96<<10 {
		return
	}
	ss := fileStreams.get(tid)
	if ss == nil || !ss.isActiveAndSender(c.userID) {
		// 暂停 / 中断 / 超时之后的分片直接丢弃，不缓冲、不落盘
		return
	}
	ss.touch()
	_, _, _, _, members := ss.info()
	c.s.Hub.Broadcast(members, map[string]any{
		"t": "file_chunk", "transfer_id": tid,
		"index": f["index"], "data": data,
	})
}

func (c *Client) onFilePause(f map[string]any) {
	tid, _ := f["transfer_id"].(string)
	ss := fileStreams.get(tid)
	if ss == nil {
		return
	}
	ss.pause(c.userID)
	_, _, _, convID, _ := ss.info()
	c.s.broadcastConv(context.Background(), convID, map[string]any{
		"t": "file_paused", "transfer_id": tid, "by": c.userID,
	}, "")
}

func (c *Client) onFileResume(f map[string]any) {
	tid, _ := f["transfer_id"].(string)
	ss := fileStreams.get(tid)
	if ss == nil {
		return
	}
	active, receivers := ss.resume(c.userID)
	_, _, _, convID, _ := ss.info()
	frame := map[string]any{
		"t": "file_resume", "transfer_id": tid, "by": c.userID,
		"active": active,
	}
	all := append(receivers, ss.senderID())
	c.s.Hub.Broadcast(all, frame)
	_ = convID
}

func (c *Client) onFileEnd(f map[string]any, kind string) {
	tid, _ := f["transfer_id"].(string)
	ss := fileStreams.get(tid)
	if ss == nil {
		return
	}
	_, _, _, convID, members := ss.info()
	fileStreams.drop(tid)
	c.s.Hub.Broadcast(append(members, ss.senderID()), map[string]any{
		"t": kind, "transfer_id": tid, "conv_id": convID, "by": c.userID,
	})
}

// ── 通话信令：只转发，媒体层可替换 ──────────────────────────
func (c *Client) onCallSignal(f map[string]any) {
	roomID, _ := f["room_id"].(string)
	if roomID == "" {
		return
	}
	ctx := context.Background()
	var convID string
	if err := c.s.Pool.QueryRow(ctx,
		`SELECT conv_id::text FROM call_rooms WHERE id=$1 AND state='active'`,
		roomID).Scan(&convID); err != nil {
		return
	}
	if !c.s.inConv(ctx, convID, c.userID) {
		return
	}
	c.s.broadcastConv(ctx, convID, map[string]any{
		"t": "call_signal", "room_id": roomID, "from": c.userID,
		"to": f["to"], "signal": f["signal"],
	}, c.userID)
}

func (c *Client) onCallHangup(f map[string]any) {
	roomID, _ := f["room_id"].(string)
	if roomID == "" {
		return
	}
	ctx := context.Background()
	var convID string
	if err := c.s.Pool.QueryRow(ctx,
		`SELECT conv_id::text FROM call_rooms WHERE id=$1`,
		roomID).Scan(&convID); err != nil {
		return
	}
	if !c.s.inConv(ctx, convID, c.userID) {
		return
	}
	_, _ = c.s.Pool.Exec(ctx,
		`UPDATE call_rooms SET state='ended' WHERE id=$1`, roomID)
	c.s.broadcastConv(ctx, convID, map[string]any{
		"t": "call_ended", "room_id": roomID, "by": c.userID,
	}, "")
}

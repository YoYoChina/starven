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
	c := &Client{s: s, userID: uid, conn: conn, send: make(chan []byte, 64)}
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
	c.conn.SetReadLimit(64 << 10)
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
			_ = c.conn.WriteMessage(websocket.TextMessage,
				[]byte(`{"t":"pong"}`))
		case "msg":
			c.onMessage(f)
		}
	}
}

func (c *Client) onMessage(f map[string]any) {
	s := c.s
	convID, _ := f["conv_id"].(string)
	content, _ := f["content"].(string)
	content = strings.TrimSpace(content)
	if convID == "" || content == "" || len(content) > 4000 {
		return
	}

	// 用独立 context，避免 WebSocket 连接关闭时把落库事务连带取消
	ctx := context.Background()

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
	payload, _ := json.Marshal(map[string]string{"content": content})
	if _, err := tx.Exec(ctx, `
		INSERT INTO messages (conv_id, seq, sender, type, payload)
		VALUES ($1,$2,$3,'text',$4::jsonb)`,
		convID, seq, c.userID, string(payload)); err != nil {
		return
	}
	if err := tx.Commit(ctx); err != nil {
		return
	}

	var nick string
	if err := s.Pool.QueryRow(ctx, `SELECT nickname FROM users WHERE id=$1`,
		c.userID).Scan(&nick); err != nil && err != pgx.ErrNoRows {
		log.Printf("查昵称: %v", err)
	}

	rows, err := s.Pool.Query(ctx,
		`SELECT user_id::text FROM conv_members WHERE conv_id=$1`, convID)
	if err != nil {
		return
	}
	defer rows.Close()
	members := []string{}
	for rows.Next() {
		var u string
		_ = rows.Scan(&u)
		members = append(members, u)
	}

	s.Hub.Broadcast(members, map[string]any{
		"t": "msg", "conv_id": convID, "seq": seq,
		"sender": c.userID, "sender_name": nick,
		"content": content,
		"created_at": time.Now().Format(time.RFC3339),
	})
}

var _ = pgx.ErrNoRows

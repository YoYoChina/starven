package app

import (
	"context"
	"net/http"
	"strings"

	"github.com/go-chi/chi/v5"
)

// POST /api/conversations —— 发起私聊或建群
// 私聊幂等：两人之间只保留一个 direct 会话，重复点「发消息」不会建出一堆空会话。
func (s *Server) handleCreateConversation(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Type      string   `json:"type"` // direct | group
		PeerID    string   `json:"peer_id"`
		Title     string   `json:"title"`
		MemberIDs []string `json:"member_ids"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, ctx := userID(r), r.Context()
	in.Type = strings.ToLower(strings.TrimSpace(in.Type))
	if in.Type == "" {
		in.Type = "group"
	}

	if in.Type == "direct" {
		if in.PeerID == "" || in.PeerID == uid {
			writeErr(w, 400, "要先选一个人")
			return
		}
		var exists int
		_ = s.Pool.QueryRow(ctx, `
			SELECT count(*) FROM users WHERE id=$1`, in.PeerID).Scan(&exists)
		if exists == 0 {
			writeErr(w, 404, "这个人不存在")
			return
		}
		var id string
		err := s.Pool.QueryRow(ctx, `
			SELECT c.id::text FROM conversations c
			JOIN conv_members a ON a.conv_id=c.id AND a.user_id=$1
			JOIN conv_members b ON b.conv_id=c.id AND b.user_id=$2
			WHERE c.is_group=false LIMIT 1`, uid, in.PeerID).Scan(&id)
		if err == nil {
			writeJSON(w, 200, map[string]any{"id": id, "type": "direct", "reused": true})
			return
		}
		var peerNick string
		_ = s.Pool.QueryRow(ctx, `SELECT nickname FROM users WHERE id=$1`, in.PeerID).Scan(&peerNick)
		tx, err := s.Pool.Begin(ctx)
		if err != nil {
			writeErr(w, 500, "创建失败")
			return
		}
		defer func() { _ = tx.Rollback(ctx) }()
		if err = tx.QueryRow(ctx, `
			INSERT INTO conversations (type, title, is_group, owner)
			VALUES ('direct', $1, false, $2) RETURNING id::text`,
			peerNick, uid).Scan(&id); err != nil {
			writeErr(w, 500, "创建失败")
			return
		}
		for _, m := range []string{uid, in.PeerID} {
			if _, err = tx.Exec(ctx, `
				INSERT INTO conv_members (conv_id, user_id) VALUES ($1,$2)
				ON CONFLICT DO NOTHING`, id, m); err != nil {
				writeErr(w, 500, "创建失败")
				return
			}
		}
		if err = tx.Commit(ctx); err != nil {
			writeErr(w, 500, "创建失败")
			return
		}
		writeJSON(w, 200, map[string]any{
			"id": id, "type": "direct", "title": peerNick, "reused": false,
		})
		return
	}

	// 群聊
	title := strings.TrimSpace(in.Title)
	if title == "" {
		title = "新群聊"
	}
	if len(in.MemberIDs) > 50 {
		writeErr(w, 400, "一次最多拉 50 人")
		return
	}
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		writeErr(w, 500, "创建失败")
		return
	}
	defer func() { _ = tx.Rollback(ctx) }()
	var id string
	if err = tx.QueryRow(ctx, `
		INSERT INTO conversations (type, title, is_group, owner)
		VALUES ('group', $1, true, $2) RETURNING id::text`, title, uid).Scan(&id); err != nil {
		writeErr(w, 500, "创建失败")
		return
	}
	members := append([]string{uid}, in.MemberIDs...)
	seen := map[string]bool{}
	for _, m := range members {
		if m == "" || seen[m] {
			continue
		}
		seen[m] = true
		if _, err = tx.Exec(ctx, `
			INSERT INTO conv_members (conv_id, user_id) VALUES ($1,$2)
			ON CONFLICT DO NOTHING`, id, m); err != nil {
			writeErr(w, 500, "创建失败")
			return
		}
	}
	if err = tx.Commit(ctx); err != nil {
		writeErr(w, 500, "创建失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"id": id, "type": "group", "title": title, "member_count": len(seen),
	})
}

// POST /api/conversations/{id}/members —— 拉人进群
func (s *Server) handleAddMembers(w http.ResponseWriter, r *http.Request) {
	var in struct {
		MemberIDs []string `json:"member_ids"`
	}
	if err := decodeJSON(r, &in); err != nil || len(in.MemberIDs) == 0 {
		writeErr(w, 400, "请求格式不对")
		return
	}
	convID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	if !s.inConv(ctx, convID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	if len(in.MemberIDs) > 50 {
		writeErr(w, 400, "一次最多拉 50 人")
		return
	}
	for _, m := range in.MemberIDs {
		if m == "" {
			continue
		}
		_, _ = s.Pool.Exec(ctx, `
			INSERT INTO conv_members (conv_id, user_id) VALUES ($1,$2)
			ON CONFLICT DO NOTHING`, convID, m)
	}
	var n int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM conv_members WHERE conv_id=$1`, convID).Scan(&n)
	s.broadcastConv(ctx, convID, map[string]any{
		"t": "members_changed", "conv_id": convID, "member_count": n,
	}, uid)
	writeJSON(w, 200, map[string]any{"member_count": n})
}

// PATCH /api/conversations/{id}/nick —— 群昵称
func (s *Server) handleMemberNick(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Nick string `json:"nick"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	convID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	if !s.inConv(ctx, convID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	nick := strings.TrimSpace(in.Nick)
	if len([]rune(nick)) > 20 {
		writeErr(w, 400, "群昵称最多 20 个字")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		UPDATE conv_members SET member_nick=$1 WHERE conv_id=$2 AND user_id=$3`,
		nick, convID, uid)
	if err != nil {
		writeErr(w, 500, "保存失败")
		return
	}
	writeJSON(w, 200, map[string]any{"nick": nick})
}

// POST /api/conversations/{id}/read —— 标记已读
func (s *Server) handleMarkRead(w http.ResponseWriter, r *http.Request) {
	convID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	if !s.inConv(ctx, convID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO message_reads (conv_id, seq, user_id)
		SELECT $1, m.seq, $2 FROM messages m
		WHERE m.conv_id=$1
		  AND m.seq > COALESCE((SELECT max(seq) FROM message_reads
		                       WHERE conv_id=$1 AND user_id=$2), 0)
		ON CONFLICT DO NOTHING`, convID, uid)
	if err != nil {
		writeErr(w, 500, "标记失败")
		return
	}
	s.broadcastConv(ctx, convID, map[string]any{
		"t": "read", "conv_id": convID, "user_id": uid,
	}, uid)
	writeJSON(w, 200, map[string]any{"ok": true})
}

// POST /api/messages/recall —— 撤回自己的消息
func (s *Server) handleRecall(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ConvID string `json:"conv_id"`
		Seq    int64  `json:"seq"`
	}
	if err := decodeJSON(r, &in); err != nil || in.ConvID == "" || in.Seq <= 0 {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, ctx := userID(r), r.Context()
	res, err := s.Pool.Exec(ctx, `
		UPDATE messages SET recalled=true, payload='{"content":"消息已撤回"}'::jsonb
		WHERE conv_id=$1 AND seq=$2 AND sender=$3 AND recalled=false`,
		in.ConvID, in.Seq, uid)
	if err != nil {
		writeErr(w, 500, "撤回失败")
		return
	}
	if res.RowsAffected() == 0 {
		writeErr(w, 409, "只能撤回自己发的消息")
		return
	}
	s.broadcastConv(ctx, in.ConvID, map[string]any{
		"t": "recall", "conv_id": in.ConvID, "seq": in.Seq, "by": uid,
	}, "")
	writeJSON(w, 200, map[string]any{"ok": true})
}

// GET /api/icebreakers?conv_id= —— 第一次私聊给 3 张可点话题卡，避免尬在「在吗」
func (s *Server) handleIcebreakers(w http.ResponseWriter, r *http.Request) {
	convID := r.URL.Query().Get("conv_id")
	uid, ctx := userID(r), r.Context()
	cards := []map[string]string{
		{"id": "b1", "text": "你也总在深夜才有思路吗？"},
		{"id": "b2", "text": "最近单曲循环的是哪首？"},
		{"id": "b3", "text": "这周有没有一件小确幸？"},
	}
	if convID != "" && s.inConv(ctx, convID, uid) {
		var n int
		_ = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM messages WHERE conv_id=$1`, convID).Scan(&n)
		if n > 0 {
			writeJSON(w, 200, map[string]any{"show": false, "cards": cards})
			return
		}
	}
	writeJSON(w, 200, map[string]any{"show": true, "cards": cards})
}

// ── 小工具 ───────────────────────────────────────────────
func (s *Server) inConv(ctx context.Context, convID, uid string) bool {
	var n int
	err := s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM conv_members WHERE conv_id=$1 AND user_id=$2`,
		convID, uid).Scan(&n)
	return err == nil && n > 0
}

// broadcastConv 给会话全体成员推帧；exclude 为空表示也推给自己
func (s *Server) broadcastConv(ctx context.Context, convID string, frame any, exclude string) {
	rows, err := s.Pool.Query(ctx,
		`SELECT user_id::text FROM conv_members WHERE conv_id=$1`, convID)
	if err != nil {
		return
	}
	defer rows.Close()
	ids := []string{}
	for rows.Next() {
		var u string
		if rows.Scan(&u) == nil && u != exclude {
			ids = append(ids, u)
		}
	}
	s.Hub.Broadcast(ids, frame)
}

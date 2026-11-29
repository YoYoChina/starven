package app

import (
	"context"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
)

// 语音通话（1v1 / 群聊多人）：
// 本批完成「房间 + 麦位 + 静音 + 挂断 + 信令转发」整套可运行骨架。
// 媒体传输层做成可替换接口（CallTransport），等第 5 批接 LiveKit / TRTC /
// 自建 WebRTC 后，不用改房间和 UI 就能出声。详见 BATCH_2.md。

// POST /api/calls —— 在会话里发起通话
func (s *Server) handleCreateCall(w http.ResponseWriter, r *http.Request) {
	var in struct {
		ConvID string `json:"conv_id"`
		Kind   string `json:"kind"` // voice | group
	}
	if err := decodeJSON(r, &in); err != nil || in.ConvID == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, ctx := userID(r), r.Context()
	if !s.inConv(ctx, in.ConvID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	kind := strings.ToLower(strings.TrimSpace(in.Kind))
	if kind != "voice" && kind != "group" {
		kind = "voice"
	}
	// 一个会话同时只允许一个活着的房间
	var existing string
	err := s.Pool.QueryRow(ctx, `
		SELECT id::text FROM call_rooms
		WHERE conv_id=$1 AND state='active'
		ORDER BY created_at DESC LIMIT 1`, in.ConvID).Scan(&existing)
	if err == nil && existing != "" {
		writeJSON(w, 200, map[string]any{"room_id": existing, "reused": true})
		return
	}
	var roomID string
	if err = s.Pool.QueryRow(ctx, `
		INSERT INTO call_rooms (conv_id, kind, created_by)
		VALUES ($1,$2,$3) RETURNING id::text`, in.ConvID, kind, uid).Scan(&roomID); err != nil {
		writeErr(w, 500, "发起失败")
		return
	}
	if _, err = s.Pool.Exec(ctx, `
		INSERT INTO call_members (room_id, user_id) VALUES ($1,$2)
		ON CONFLICT DO NOTHING`, roomID, uid); err != nil {
		writeErr(w, 500, "发起失败")
		return
	}
	s.broadcastConv(ctx, in.ConvID, map[string]any{
		"t": "call_ring", "room_id": roomID, "conv_id": in.ConvID,
		"kind": kind, "from": uid,
	}, uid)
	writeJSON(w, 200, map[string]any{
		"room_id": roomID, "conv_id": in.ConvID, "kind": kind, "reused": false,
	})
}

// GET /api/calls/{id} —— 房间状态与麦位
func (s *Server) handleCallState(w http.ResponseWriter, r *http.Request) {
	roomID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	var convID, kind, state string
	err := s.Pool.QueryRow(ctx, `
		SELECT conv_id::text, kind, state FROM call_rooms WHERE id=$1`,
		roomID).Scan(&convID, &kind, &state)
	if err != nil {
		writeErr(w, 404, "房间不存在")
		return
	}
	if !s.inConv(ctx, convID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT cm.user_id::text, u.nickname, cm.muted, cm.joined_at
		FROM call_members cm JOIN users u ON u.id=cm.user_id
		WHERE cm.room_id=$1 ORDER BY cm.joined_at`, roomID)
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	defer rows.Close()
	members := []map[string]any{}
	for rows.Next() {
		var id, nick string
		var muted bool
		var ts time.Time
		if rows.Scan(&id, &nick, &muted, &ts) == nil {
			members = append(members, map[string]any{
				"user_id": id, "nickname": nick, "muted": muted,
			})
		}
	}
	writeJSON(w, 200, map[string]any{
		"room_id": roomID, "conv_id": convID, "kind": kind,
		"state": state, "members": members,
	})
}

// POST /api/calls/{id}/join
func (s *Server) handleCallJoin(w http.ResponseWriter, r *http.Request) {
	roomID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	var convID, state string
	if err := s.Pool.QueryRow(ctx, `
		SELECT conv_id::text, state FROM call_rooms WHERE id=$1`,
		roomID).Scan(&convID, &state); err != nil {
		writeErr(w, 404, "房间不存在")
		return
	}
	if state != "active" {
		writeErr(w, 409, "通话已经结束了")
		return
	}
	if !s.inConv(ctx, convID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	if _, err := s.Pool.Exec(ctx, `
		INSERT INTO call_members (room_id, user_id) VALUES ($1,$2)
		ON CONFLICT (room_id, user_id) DO UPDATE SET joined_at=now()`,
		roomID, uid); err != nil {
		writeErr(w, 500, "加入失败")
		return
	}
	var nick string
	_ = s.Pool.QueryRow(ctx, `SELECT nickname FROM users WHERE id=$1`, uid).Scan(&nick)
	s.broadcastConv(ctx, convID, map[string]any{
		"t": "call_joined", "room_id": roomID, "conv_id": convID,
		"user_id": uid, "nickname": nick,
	}, uid)
	writeJSON(w, 200, map[string]any{"ok": true, "members": s.callMembers(ctx, roomID)})
}

// POST /api/calls/{id}/leave
func (s *Server) handleCallLeave(w http.ResponseWriter, r *http.Request) {
	roomID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	var convID string
	if err := s.Pool.QueryRow(ctx,
		`SELECT conv_id::text FROM call_rooms WHERE id=$1`, roomID).Scan(&convID); err != nil {
		writeErr(w, 404, "房间不存在")
		return
	}
	if _, err := s.Pool.Exec(ctx,
		`DELETE FROM call_members WHERE room_id=$1 AND user_id=$2`, roomID, uid); err != nil {
		writeErr(w, 500, "退出失败")
		return
	}
	left := s.callMembers(ctx, roomID)
	if len(left) == 0 {
		_, _ = s.Pool.Exec(ctx,
			`UPDATE call_rooms SET state='ended' WHERE id=$1`, roomID)
	}
	s.broadcastConv(ctx, convID, map[string]any{
		"t": "call_left", "room_id": roomID, "conv_id": convID,
		"user_id": uid, "remaining": len(left),
	}, "")
	writeJSON(w, 200, map[string]any{"ok": true, "remaining": len(left)})
}

// POST /api/calls/{id}/mute
func (s *Server) handleCallMute(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Muted bool `json:"muted"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	roomID := chi.URLParam(r, "id")
	uid, ctx := userID(r), r.Context()
	var convID string
	if err := s.Pool.QueryRow(ctx,
		`SELECT conv_id::text FROM call_rooms WHERE id=$1`, roomID).Scan(&convID); err != nil {
		writeErr(w, 404, "房间不存在")
		return
	}
	if _, err := s.Pool.Exec(ctx, `
		UPDATE call_members SET muted=$1 WHERE room_id=$2 AND user_id=$3`,
		in.Muted, roomID, uid); err != nil {
		writeErr(w, 500, "操作失败")
		return
	}
	s.broadcastConv(ctx, convID, map[string]any{
		"t": "call_mute", "room_id": roomID, "user_id": uid, "muted": in.Muted,
	}, uid)
	writeJSON(w, 200, map[string]any{"ok": true})
}

func (s *Server) callMembers(ctx context.Context, roomID string) []string {
	rows, err := s.Pool.Query(ctx,
		`SELECT user_id::text FROM call_members WHERE room_id=$1`, roomID)
	if err != nil {
		return nil
	}
	defer rows.Close()
	ids := []string{}
	for rows.Next() {
		var u string
		if rows.Scan(&u) == nil {
			ids = append(ids, u)
		}
	}
	return ids
}

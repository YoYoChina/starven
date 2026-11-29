package app

import (
	"net/http"
	"os"
	"strings"
	"time"

	"github.com/golang-jwt/jwt/v5"
)

// 第 7 批：真实语音媒体层（自建 LiveKit SFU）。
// 房间 / 麦位 / 信令沿用第 2 批的 call_rooms，这里只负责签发 LiveKit
// AccessToken；客户端拿到 token 后直连 wss://.../rtc 推拉音频流。
// 默认值与 server/livekit.yaml 里的 keys 保持一致，服务器 .env 不配置也能跑。
func lkEnv(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

// POST /api/rtc/token —— 为当前用户在指定通话房间签发 LiveKit JWT
func (s *Server) handleCallToken(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RoomID string `json:"room_id"`
	}
	if err := decodeJSON(r, &in); err != nil || in.RoomID == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, ctx := userID(r), r.Context()

	var convID string
	if err := s.Pool.QueryRow(ctx, `
		SELECT conv_id::text FROM call_rooms
		WHERE id=$1 AND state='active'`, in.RoomID).Scan(&convID); err != nil {
		writeErr(w, 404, "房间不存在或已结束")
		return
	}
	if !s.inConv(ctx, convID, uid) {
		writeErr(w, 403, "不在这个会话里")
		return
	}

	apiKey := lkEnv("LIVEKIT_API_KEY", "starven_lk")
	apiSecret := lkEnv("LIVEKIT_API_SECRET", "starven_lk_secret_2026_x7Qp")
	publicURL := lkEnv("LIVEKIT_PUBLIC_URL", "wss://m.starven.cn/rtc")
	roomName := "starven_" + strings.ReplaceAll(in.RoomID, "-", "")

	var nick string
	_ = s.Pool.QueryRow(ctx, `SELECT nickname FROM users WHERE id=$1`, uid).Scan(&nick)
	if nick == "" {
		nick = "伙伴"
	}

	now := time.Now()
	claims := jwt.MapClaims{
		"iss":      apiKey,
		"sub":      uid,
		"nbf":      now.Add(-10 * time.Second).Unix(),
		"exp":      now.Add(2 * time.Hour).Unix(),
		"name":     nick,
		"metadata": "{}",
		"video": map[string]any{
			"room":            roomName,
			"roomJoin":        true,
			"canPublish":      true,
			"canSubscribe":    true,
			"canPublishData":  true,
			"canPublishSources": []string{"microphone"},
		},
	}
	tok, err := jwt.NewWithClaims(jwt.SigningMethodHS256, claims).SignedString([]byte(apiSecret))
	if err != nil {
		writeErr(w, 500, "签发失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"url": publicURL, "token": tok, "room": roomName,
	})
}

package app

import (
	"net/http"
	"strconv"
	"time"
)

// GET /api/feed?limit=40 —— 运营话题位 + 官方种子内容池
func (s *Server) handleFeed(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()

	limit := 30
	if v, err := strconv.Atoi(r.URL.Query().Get("limit")); err == nil {
		if v >= 1 && v <= 60 {
			limit = v
		}
	}

	var topic, sub string
	_ = s.Pool.QueryRow(ctx,
		`SELECT title, subtitle FROM official_topics WHERE id=1`).Scan(&topic, &sub)

	rows, err := s.Pool.Query(ctx, `
		SELECT p.id::text, p.body, p.topic, u.nickname,
		       (SELECT count(*) FROM post_reactions x WHERE x.post_id = p.id),
		       EXISTS (SELECT 1 FROM post_reactions x
		               WHERE x.post_id = p.id AND x.user_id = $1),
		       p.created_at
		FROM posts p
		JOIN users u ON u.id = p.author
		ORDER BY p.created_at DESC, p.id DESC
		LIMIT $2`, uid, limit)
	if err != nil {
		writeErr(w, 500, "动态加载失败")
		return
	}
	defer rows.Close()

	items := []map[string]any{}
	for rows.Next() {
		var id, body, tag, nick string
		var sameCount int
		var mySame bool
		var ts time.Time
		if err := rows.Scan(&id, &body, &tag, &nick, &sameCount, &mySame, &ts); err != nil {
			continue
		}
		if nick == "" {
			nick = "伙伴"
		}
		items = append(items, map[string]any{
			"id": id, "body": body, "topic": tag, "nickname": nick,
			"same_count": sameCount, "my_same": mySame,
			"created_at": ts.Format(time.RFC3339),
		})
	}
	writeJSON(w, 200, map[string]any{
		"topic": topic, "topic_sub": sub, "items": items,
	})
}

// POST /api/feed/same —— 「也想要同款」：把回复变成比写评论更轻的一下
func (s *Server) handleFeedSame(w http.ResponseWriter, r *http.Request) {
	var in struct {
		PostID string `json:"post_id"`
	}
	if err := decodeJSON(r, &in); err != nil || in.PostID == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, ctx := userID(r), r.Context()

	var exists bool
	if err := s.Pool.QueryRow(ctx,
		`SELECT EXISTS (SELECT 1 FROM posts WHERE id=$1)`, in.PostID).Scan(&exists); err != nil || !exists {
		writeErr(w, 404, "这条动态不见了")
		return
	}
	if _, err := s.Pool.Exec(ctx, `
		INSERT INTO post_reactions (post_id, user_id) VALUES ($1, $2)
		ON CONFLICT (post_id, user_id) DO NOTHING`, in.PostID, uid); err != nil {
		writeErr(w, 500, "操作失败")
		return
	}
	var n int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM post_reactions WHERE post_id=$1`, in.PostID).Scan(&n)
	_, _ = s.grantPoints(ctx, uid, 1, "也想要同款", "same", 5)
	writeJSON(w, 200, map[string]any{"post_id": in.PostID, "same_count": n})
}

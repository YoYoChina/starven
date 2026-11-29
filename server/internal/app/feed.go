package app

import (
	"net/http"
	"strconv"
	"time"
)

// GET /api/feed?limit=40&tab=all|friends|circle —— QQ 动态形式的流
func (s *Server) handleFeed(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()

	limit := 30
	if v, err := strconv.Atoi(r.URL.Query().Get("limit")); err == nil {
		if v >= 1 && v <= 60 {
			limit = v
		}
	}
	tab := r.URL.Query().Get("tab")
	if tab == "" {
		tab = "all"
	}

	var topic, sub string
	_ = s.Pool.QueryRow(ctx,
		`SELECT title, subtitle FROM official_topics WHERE id=1`).Scan(&topic, &sub)

	where := `p.visibility <> 'circle' OR p.author = $1`
	switch tab {
	case "friends":
		where = `(p.visibility IN ('public','friends') OR p.author = $1)`
	case "circle":
		where = `p.author IN (
			SELECT m2.user_id FROM circle_members m1
			JOIN circle_members m2 ON m2.circle_id = m1.circle_id
			WHERE m1.user_id = $1) OR p.author = $1`
	}

	rows, err := s.Pool.Query(ctx, `
		SELECT p.id::text, p.body, p.topic, u.nickname,
		       COALESCE(u.avatar,''),
		       (SELECT count(*) FROM post_reactions x WHERE x.post_id = p.id),
		       EXISTS (SELECT 1 FROM post_reactions x
		               WHERE x.post_id = p.id AND x.user_id = $1),
		       (SELECT count(*) FROM post_comments c
		        WHERE c.post_id = p.id AND c.deleted = false),
		       (SELECT count(*) FROM post_likes l WHERE l.post_id = p.id),
		       EXISTS (SELECT 1 FROM post_likes l WHERE l.post_id = p.id AND l.user_id = $1),
		       EXISTS (SELECT 1 FROM saved_posts sp WHERE sp.post_id = p.id AND sp.user_id = $1),
		       COALESCE((SELECT m.url FROM post_media m WHERE m.post_id = p.id
		                 ORDER BY m.id ASC LIMIT 1), ''),
		       p.visibility, p.created_at
		FROM posts p
		JOIN users u ON u.id = p.author
		WHERE `+where+`
		ORDER BY p.created_at DESC, p.id DESC
		LIMIT $2`, uid, limit)
	if err != nil {
		writeErr(w, 500, "动态加载失败")
		return
	}
	defer rows.Close()

	items := []map[string]any{}
	for rows.Next() {
		var id, body, tag, nick, avatar, image, vis string
		var sameCount, commentCount, likeCount int
		var mySame, myLike, saved bool
		var ts time.Time
		if err := rows.Scan(&id, &body, &tag, &nick, &avatar, &sameCount, &mySame,
			&commentCount, &likeCount, &myLike, &saved, &image, &vis, &ts); err != nil {
			continue
		}
		if nick == "" {
			nick = "伙伴"
		}
		items = append(items, map[string]any{
			"id": id, "body": body, "topic": tag, "nickname": nick,
			"avatar": avatar, "image_url": image, "visibility": vis,
			"same_count": sameCount, "my_same": mySame,
			"comment_count": commentCount, "like_count": likeCount,
			"my_like": myLike, "saved": saved,
			"created_at": ts.Format(time.RFC3339),
		})
	}
	writeJSON(w, 200, map[string]any{
		"topic": topic, "topic_sub": sub, "tab": tab, "items": items,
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

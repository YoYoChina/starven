package app

import (
	"context"
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// ── 积分发放：所有行为统一走这里，带同类每日上限防刷 ──────────
// task 为空表示不受每日次数限制（如会员到期补偿），
// dailyCap > 0 时同类行为一天最多发这么多次。
func (s *Server) grantPoints(ctx context.Context, uid string, delta int,
	reason, task string, dailyCap int) (int, bool) {
	if delta <= 0 || uid == "" {
		return 0, false
	}
	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		return 0, false
	}
	defer func() { _ = tx.Rollback(ctx) }()

	if task != "" && dailyCap > 0 {
		var times int
		err = tx.QueryRow(ctx, `
			INSERT INTO point_tasks (user_id, day, task, times)
			VALUES ($1, $2::date, $3, 1)
			ON CONFLICT (user_id, day, task)
			DO UPDATE SET times = point_tasks.times + 1
			RETURNING times`, uid, s.Today(), task).Scan(&times)
		if err != nil || times > dailyCap {
			return 0, false
		}
	}

	var balance int
	err = tx.QueryRow(ctx, `
		INSERT INTO user_points (user_id, balance) VALUES ($1, $2)
		ON CONFLICT (user_id) DO UPDATE
		  SET balance = user_points.balance + EXCLUDED.balance,
		      updated_at = now()
		RETURNING balance`, uid, delta).Scan(&balance)
	if err != nil {
		return 0, false
	}
	if _, err = tx.Exec(ctx, `
		INSERT INTO point_logs (user_id, delta, reason)
		VALUES ($1, $2, $3)`, uid, delta, reason); err != nil {
		return 0, false
	}
	if err = tx.Commit(ctx); err != nil {
		return 0, false
	}
	return balance, true
}

// 当前有效会员档位：过期自动回落 free，不用定时任务
func (s *Server) userTier(ctx context.Context, uid string) string {
	var tier string
	err := s.Pool.QueryRow(ctx, `
		SELECT CASE
		    WHEN expires_at IS NOT NULL AND expires_at < now() THEN 'free'
		    ELSE tier END
		FROM memberships WHERE user_id=$1`, uid).Scan(&tier)
	if errors.Is(err, pgx.ErrNoRows) || err != nil || tier == "" {
		return "free"
	}
	return tier
}

// 会员权益差异化：图片/语音单条上限
func (s *Server) mediaCapFor(ctx context.Context, uid string) int64 {
	switch s.userTier(ctx, uid) {
	case "basic":
		return 20 << 20
	case "pro":
		return 50 << 20
	default:
		return 5 << 20
	}
}

// 语音房席位上限
func (s *Server) callSeatLimit(ctx context.Context, uid string) int {
	switch s.userTier(ctx, uid) {
	case "basic":
		return 16
	case "pro":
		return 32
	default:
		return 8
	}
}

// ── GET /api/me/points/logs ────────────────────────────────
func (s *Server) handlePointLogs(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()
	rows, err := s.Pool.Query(ctx, `
		SELECT delta, reason, created_at
		FROM point_logs WHERE user_id=$1
		ORDER BY created_at DESC, id DESC LIMIT 60`, uid)
	if err != nil {
		writeErr(w, 500, "流水查询失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var delta int
		var reason string
		var ts time.Time
		if rows.Scan(&delta, &reason, &ts) == nil {
			items = append(items, map[string]any{
				"delta": delta, "reason": reason,
				"created_at": ts.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

// ── GET /api/me/streak ─────────────────────────────────────
// 连续签到：今天签了算今天，今天没签但昨天签了仍显示已连续天数
func (s *Server) handleStreak(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()
	var streak int
	_ = s.Pool.QueryRow(ctx, `
		WITH d AS (
		  SELECT day,
		         day - (row_number() OVER (ORDER BY day))::int AS grp
		  FROM signin_logs WHERE user_id=$1
		), g AS (
		  SELECT grp, count(*)::int AS n, max(day) AS last_day
		  FROM d GROUP BY grp
		)
		SELECT COALESCE((
		  SELECT n FROM g
		  WHERE last_day >= current_date - 1
		  ORDER BY last_day DESC LIMIT 1
		), 0)`, uid).Scan(&streak)

	var todaySigned bool
	_ = s.Pool.QueryRow(ctx, `
		SELECT EXISTS (SELECT 1 FROM signin_logs
		               WHERE user_id=$1 AND day=$2::date)`,
		uid, s.Today()).Scan(&todaySigned)

	writeJSON(w, 200, map[string]any{
		"streak": streak, "today_signed": todaySigned,
		"next_badge_at": 7,
	})
}

// ── GET /api/me/badges ─────────────────────────────────────
// 身份徽章由行为自然获得，不售卖、不可购买
func (s *Server) handleBadges(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()
	var answers, msgs, posts, cheers int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM answers WHERE user_id=$1`, uid).Scan(&answers)
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM messages WHERE sender=$1`, uid).Scan(&msgs)
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM posts WHERE author=$1`, uid).Scan(&posts)
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM answers a
		JOIN notify_log n ON n.ref_key = a.id::text
		WHERE a.user_id=$1 AND n.category='reply'`, uid).Scan(&cheers)

	var streak int
	_ = s.Pool.QueryRow(ctx, `
		WITH d AS (
		  SELECT day, day - (row_number() OVER (ORDER BY day))::int AS grp
		  FROM signin_logs WHERE user_id=$1
		), g AS (SELECT grp, count(*)::int AS n, max(day) AS last_day
		         FROM d GROUP BY grp)
		SELECT COALESCE((SELECT n FROM g WHERE last_day >= current_date - 1
		                 ORDER BY last_day DESC LIMIT 1), 0)`, uid).Scan(&streak)

	type badge struct {
		Key, Name, Desc, Icon string
		Progress, Target      int
		Earned                bool
	}
	list := []badge{
		{"talker", "话题达人", "答过 10 道今日一问", "💡", answers, 10, answers >= 10},
		{"buddy", "活跃搭子", "发过 100 条消息", "🤝", msgs, 100, msgs >= 100},
		{"writer", "种子作者", "发过 3 条动态", "✍️", posts, 3, posts >= 3},
		{"echo", "同频星人", "被接住 5 次", "✨", cheers, 5, cheers >= 5},
		{"streak", "连签达人", "连续签到 7 天", "🔥", streak, 7, streak >= 7},
	}
	items := []map[string]any{}
	earned := 0
	for _, b := range list {
		if b.Earned {
			earned++
		}
		p := b.Progress
		if p > b.Target {
			p = b.Target
		}
		items = append(items, map[string]any{
			"key": b.Key, "name": b.Name, "desc": b.Desc, "icon": b.Icon,
			"progress": p, "target": b.Target, "earned": b.Earned,
		})
	}
	writeJSON(w, 200, map[string]any{
		"items": items, "earned": earned, "total": len(list),
	})
}

// ── GET /api/me/member/history ─────────────────────────────
func (s *Server) handleMemberHistory(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()
	rows, err := s.Pool.Query(ctx, `
		SELECT tier, cost, expires_at, created_at
		FROM member_history WHERE user_id=$1
		ORDER BY created_at DESC LIMIT 30`, uid)
	if err != nil {
		writeErr(w, 500, "记录查询失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var tier string
		var cost int
		var exp, ts time.Time
		if rows.Scan(&tier, &cost, &exp, &ts) == nil {
			items = append(items, map[string]any{
				"tier": tier, "cost": cost,
				"expires_at": exp.Format(time.RFC3339),
				"created_at": ts.Format(time.RFC3339),
			})
		}
	}
	var tier string
	var expires string
	_ = s.Pool.QueryRow(ctx, `
		SELECT tier, COALESCE(expires_at::text, '')
		FROM memberships WHERE user_id=$1`, uid).Scan(&tier, &expires)
	if tier == "" {
		tier = "free"
	}
	writeJSON(w, 200, map[string]any{
		"tier": tier, "expires_at": expires,
		"expires_soon": expires != "",
		"items": items,
	})
}

// ── 轻度共创：投票选下期话题 ────────────────────────────────
func (s *Server) handleTopicPoll(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()
	var myVote string
	_ = s.Pool.QueryRow(ctx,
		`SELECT option_id FROM topic_votes WHERE user_id=$1`, uid).Scan(&myVote)

	rows, err := s.Pool.Query(ctx, `
		SELECT o.id, o.title,
		       (SELECT count(*) FROM topic_votes v WHERE v.option_id=o.id)
		FROM topic_options o WHERE o.active=true
		ORDER BY o.id`)
	if err != nil {
		writeErr(w, 500, "投票查询失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	total := 0
	for rows.Next() {
		var id, title string
		var n int
		if rows.Scan(&id, &title, &n) == nil {
			items = append(items, map[string]any{
				"id": id, "title": title, "votes": n,
			})
			total += n
		}
	}
	writeJSON(w, 200, map[string]any{
		"items": items, "total": total, "my_vote": myVote,
		"note": "每周票数最高的候选会成为下周主线",
	})
}

func (s *Server) handleTopicVote(w http.ResponseWriter, r *http.Request) {
	var in struct {
		OptionID string `json:"option_id"`
	}
	if err := decodeJSON(r, &in); err != nil || in.OptionID == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, ctx := userID(r), r.Context()
	var exists bool
	if err := s.Pool.QueryRow(ctx,
		`SELECT EXISTS (SELECT 1 FROM topic_options WHERE id=$1 AND active=true)`,
		in.OptionID).Scan(&exists); err != nil || !exists {
		writeErr(w, 404, "这个候选不存在")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO topic_votes (user_id, option_id) VALUES ($1,$2)
		ON CONFLICT (user_id) DO UPDATE
		  SET option_id = EXCLUDED.option_id, created_at = now()`,
		uid, in.OptionID)
	if err != nil {
		writeErr(w, 500, "投票失败")
		return
	}
	// 投票也算一次轻互动，每天最多 +2
	_, _ = s.grantPoints(ctx, uid, 2, "参与话题共创", "topic_vote", 1)
	s.handleTopicPoll(w, r)
}

func (s *Server) handleTopicNominate(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Title string `json:"title"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	title := strings.TrimSpace(in.Title)
	if len([]rune(title)) < 4 || len([]rune(title)) > 40 {
		writeErr(w, 400, "话题写 4–40 个字就好")
		return
	}
	uid, ctx := userID(r), r.Context()
	if _, err := s.Pool.Exec(ctx, `
		INSERT INTO topic_nominations (user_id, title) VALUES ($1,$2)`,
		uid, title); err != nil {
		writeErr(w, 500, "提名失败")
		return
	}
	_, _ = s.grantPoints(ctx, uid, 3, "提名运营话题", "topic_nominate", 1)
	writeJSON(w, 200, map[string]any{"ok": true, "title": title})
}

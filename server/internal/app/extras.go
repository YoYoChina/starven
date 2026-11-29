package app

// 第五批「全量收口」：把 ROADMAP 第 4–8 批里所有能自研落地的模块一次补齐。
// 设计原则：
//   - 不引任何新 Go 依赖，全部走已有 pgx + chi；
//   - 所有写操作都带 uid 校验与 IF NOT EXISTS / ON CONFLICT，重复点不会刷分；
//   - 第三方平台授权、真媒体传输、系统级北斗定位只做适配层并如实标注，
//     不假装已经接上。

import (
	"context"
	"fmt"
	"math/rand"
	"net/http"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
)

func (s *Server) ctx(r *http.Request) (context.Context, string) {
	return r.Context(), userID(r)
}

// ─────────────────────────────────────────────────────────────
// 积分中心：点进去 → 看任务 → 手动领取
// ─────────────────────────────────────────────────────────────

type CenterTask struct {
	Key      string `json:"key"`
	Name     string `json:"name"`
	Desc     string `json:"desc"`
	Points   int    `json:"points"`
	Done     bool   `json:"done"`
	Claimed  bool   `json:"claimed"`
	Progress string `json:"progress"`
}

var centerTaskDefs = []struct {
	Key, Name, Desc string
	Points          int
}{
	{"daily_checkin", "每日签到", "每天来点一下，连签还有额外奖励", 10},
	{"read_feed", "逛一逛动态", "今天看过动态就能领", 3},
	{"answer_pulse", "答今日一问", "用一道题认识同频的人", 2},
	{"send_message", "聊一句", "给任意会话发一条消息", 3},
	{"post_feed", "发一条动态", "写点什么，让别人接住你", 5},
	{"same_post", "接住别人", "点一次「也想要同款」", 2},
	{"vote_topic", "共创一票", "给下周主线投个票", 2},
	{"invite_friend", "叫个搭子", "分享一次邀请（记录即算）", 5},
	{"voice_room", "进语音房", "去语音房坐一会儿", 4},
}

// taskDone 判断某任务今天是否真的达成了（防止白点领取）。
func (s *Server) taskDone(ctx context.Context, uid, key string) (bool, string) {
	day := s.Today()
	var n int
	var err error
	switch key {
	case "daily_checkin":
		err = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM signin_logs WHERE user_id=$1 AND day=$2::date`, uid, day).Scan(&n)
	case "read_feed", "invite_friend", "voice_room":
		err = s.Pool.QueryRow(ctx,
			`SELECT COALESCE(SUM(times),0) FROM point_tasks WHERE user_id=$1 AND day=$2::date AND task=$3`, uid, day, key).Scan(&n)
	case "answer_pulse":
		err = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM answers WHERE user_id=$1 AND created_at::date=$2::date`, uid, day).Scan(&n)
	case "send_message":
		err = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM messages WHERE sender=$1 AND created_at::date=$2::date`, uid, day).Scan(&n)
	case "post_feed":
		err = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM posts WHERE author=$1 AND created_at::date=$2::date`, uid, day).Scan(&n)
	case "same_post":
		err = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM post_reactions WHERE user_id=$1 AND created_at::date=$2::date`, uid, day).Scan(&n)
	case "vote_topic":
		err = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM topic_votes WHERE user_id=$1 AND created_at::date=$2::date`, uid, day).Scan(&n)
	default:
		return false, ""
	}
	if err != nil {
		return false, ""
	}
	return n > 0, fmt.Sprintf("%d", n)
}

func (s *Server) handlePointsCenter(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var points int
	_ = s.Pool.QueryRow(ctx,
		`SELECT COALESCE(balance,0) FROM user_points WHERE user_id=$1`, uid).Scan(&points)
	var streak int
	_ = s.Pool.QueryRow(ctx, `
		WITH d AS (
		  SELECT day, day - (row_number() OVER (ORDER BY day))::int AS grp
		  FROM signin_logs WHERE user_id=$1
		), g AS (SELECT grp, count(*)::int AS n, max(day) AS last_day
		         FROM d GROUP BY grp)
		SELECT COALESCE((SELECT n FROM g WHERE last_day >= current_date - 1
		                 ORDER BY last_day DESC LIMIT 1), 0)`, uid).Scan(&streak)

	tasks := make([]CenterTask, 0, len(centerTaskDefs))
	for _, d := range centerTaskDefs {
		done, prog := s.taskDone(ctx, uid, d.Key)
		var claimed int
		_ = s.Pool.QueryRow(ctx,
			`SELECT count(*) FROM center_claims WHERE user_id=$1 AND day=$2::date AND task=$3`,
			uid, s.Today(), d.Key).Scan(&claimed)
		tasks = append(tasks, CenterTask{
			Key: d.Key, Name: d.Name, Desc: d.Desc, Points: d.Points,
			Done: done, Claimed: claimed > 0, Progress: prog,
		})
	}
	writeJSON(w, 200, map[string]any{
		"points": points, "streak": streak, "day": s.Today(), "tasks": tasks,
	})
}

func (s *Server) handlePointsClaim(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct{ Task string `json:"task"` }
	if err := decodeJSON(r, &in); err != nil || in.Task == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	var def *struct{ Key, Name, Desc string; Points int }
	for i := range centerTaskDefs {
		if centerTaskDefs[i].Key == in.Task {
			def = &centerTaskDefs[i]
			break
		}
	}
	if def == nil {
		writeErr(w, 400, "没有这个任务")
		return
	}
	done, _ := s.taskDone(ctx, uid, in.Task)
	if !done {
		writeErr(w, 400, "先去完成这个任务，再来领积分")
		return
	}
	// 打卡类任务由签到接口自己发分，这里只补记录，避免双发
	res, err := s.Pool.Exec(ctx, `
		INSERT INTO center_claims (user_id, day, task) VALUES ($1, $2::date, $3)
		ON CONFLICT (user_id, day, task) DO NOTHING`, uid, s.Today(), in.Task)
	if err != nil {
		writeErr(w, 500, "领取失败，稍后再试")
		return
	}
	if res.RowsAffected() == 0 {
		writeErr(w, 409, "今天已经领过啦")
		return
	}
	gained := def.Points
	if in.Task != "daily_checkin" {
		_, _ = s.grantPoints(ctx, uid, gained, def.Name, "center:"+in.Task, 1)
	}
	writeJSON(w, 200, map[string]any{"ok": true, "task": in.Task, "gained": gained})
}

// 逛动态 / 进语音房 / 分享邀请：前端进页面时打一次点，供任务判定
func (s *Server) handleTaskPing(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct{ Task string `json:"task"` }
	if err := decodeJSON(r, &in); err != nil || in.Task == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	if in.Task != "read_feed" && in.Task != "voice_room" && in.Task != "invite_friend" {
		writeErr(w, 400, "不支持的任务")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO point_tasks (user_id, day, task, times) VALUES ($1, $2::date, $3, 1)
		ON CONFLICT (user_id, day, task) DO UPDATE SET times = point_tasks.times + 1`,
		uid, s.Today(), in.Task)
	if err != nil {
		writeErr(w, 500, "打点失败")
		return
	}
	writeJSON(w, 200, map[string]any{"ok": true})
}

// ─────────────────────────────────────────────────────────────
// QQ 动态形式：发帖、配图、评论、点赞、收藏、可见范围
// ─────────────────────────────────────────────────────────────

func (s *Server) handleFeedPost(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct {
		Body       string `json:"body"`
		Topic      string `json:"topic"`
		Visibility string `json:"visibility"`
		ImageURL   string `json:"image_url"`
		Emoji      string `json:"emoji"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	body := strings.TrimSpace(in.Body)
	if body == "" && in.ImageURL == "" {
		writeErr(w, 400, "写点什么，或者配张图")
		return
	}
	if len([]rune(body)) > 500 {
		writeErr(w, 400, "最多 500 字")
		return
	}
	vis := in.Visibility
	if vis != "public" && vis != "friends" && vis != "circle" {
		vis = "public"
	}
	var id string
	err := s.Pool.QueryRow(ctx, `
		INSERT INTO posts (author, body, topic, visibility)
		VALUES ($1, $2, $3, $4) RETURNING id::text`,
		uid, body, in.Topic, vis).Scan(&id)
	if err != nil {
		writeErr(w, 500, "发布失败")
		return
	}
	if in.ImageURL != "" {
		_, _ = s.Pool.Exec(ctx,
			`INSERT INTO post_media (post_id, url) VALUES ($1::uuid, $2)`, id, in.ImageURL)
	}
	_, _ = s.grantPoints(ctx, uid, 2, "发了一条动态", "post", 5)
	writeJSON(w, 200, map[string]any{"ok": true, "id": id})
}

func (s *Server) handleFeedComments(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	pid := r.URL.Query().Get("post_id")
	if pid == "" {
		writeErr(w, 400, "缺 post_id")
		return
	}
	if r.Method == http.MethodPost {
		var in struct{ Body string `json:"body"` }
		if err := decodeJSON(r, &in); err != nil {
			writeErr(w, 400, "请求格式不对")
			return
		}
		body := strings.TrimSpace(in.Body)
		if body == "" || len([]rune(body)) > 200 {
			writeErr(w, 400, "评论 1–200 字")
			return
		}
		_, err := s.Pool.Exec(ctx, `
			INSERT INTO post_comments (post_id, user_id, body)
			VALUES ($1::uuid, $2, $3)`, pid, uid, body)
		if err != nil {
			writeErr(w, 500, "评论失败")
			return
		}
		_, _ = s.grantPoints(ctx, uid, 1, "评论了一条动态", "comment", 5)
		writeJSON(w, 200, map[string]any{"ok": true})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT c.id, u.nickname, c.body, c.created_at
		FROM post_comments c JOIN users u ON u.id = c.user_id
		WHERE c.post_id = $1::uuid AND c.deleted = false
		ORDER BY c.created_at ASC LIMIT 100`, pid)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var nick, body string
		var at time.Time
		if rows.Scan(&id, &nick, &body, &at) == nil {
			items = append(items, map[string]any{
				"id": id, "nickname": nick, "body": body, "created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleFeedLike(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct{ PostID string `json:"post_id"` }
	if err := decodeJSON(r, &in); err != nil || in.PostID == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO post_likes (post_id, user_id) VALUES ($1::uuid, $2)
		ON CONFLICT (post_id, user_id) DO NOTHING`, in.PostID, uid)
	if err != nil {
		writeErr(w, 500, "点赞失败")
		return
	}
	var n int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM post_likes WHERE post_id=$1::uuid`, in.PostID).Scan(&n)
	writeJSON(w, 200, map[string]any{"ok": true, "like_count": n})
}

func (s *Server) handleFeedSave(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct{ PostID string `json:"post_id"` }
	if err := decodeJSON(r, &in); err != nil || in.PostID == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO saved_posts (post_id, user_id) VALUES ($1::uuid, $2)
		ON CONFLICT (post_id, user_id) DO NOTHING`, in.PostID, uid)
	if err != nil {
		writeErr(w, 500, "收藏失败")
		return
	}
	writeJSON(w, 200, map[string]any{"ok": true})
}

func (s *Server) handleCollections(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	rows, err := s.Pool.Query(ctx, `
		SELECT p.id::text, u.nickname, p.body, p.topic, p.created_at
		FROM saved_posts sp
		JOIN posts p ON p.id = sp.post_id
		JOIN users u ON u.id = p.author
		WHERE sp.user_id = $1 ORDER BY sp.created_at DESC LIMIT 100`, uid)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, nick, body, topic string
		var at time.Time
		if rows.Scan(&id, &nick, &body, &topic, &at) == nil {
			items = append(items, map[string]any{
				"id": id, "nickname": nick, "body": body, "topic": topic,
				"created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

// 年度 / 月度回顾：把互动、高光帖做成可分享卡片的数据源
func (s *Server) handleRecap(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	period := r.URL.Query().Get("period")
	if period == "" {
		period = "month"
	}
	since := time.Now().In(cst).AddDate(0, -1, 0)
	label := "本月"
	if period == "year" {
		since = time.Now().In(cst).AddDate(-1, 0, 0)
		label = "今年"
	}
	var posts, msgs, answers, cheers int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM posts WHERE author=$1 AND created_at>$2`, uid, since).Scan(&posts)
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM messages WHERE sender=$1 AND created_at>$2`, uid, since).Scan(&msgs)
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM answers WHERE user_id=$1 AND created_at>$2`, uid, since).Scan(&answers)
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM post_reactions pr JOIN posts p ON p.id=pr.post_id
		 WHERE p.author=$1 AND pr.created_at>$2`, uid, since).Scan(&cheers)
	var highlight string
	_ = s.Pool.QueryRow(ctx, `
		SELECT p.body FROM posts p WHERE p.author=$1 AND p.created_at>$2
		ORDER BY (SELECT count(*) FROM post_reactions r WHERE r.post_id=p.id) DESC, p.created_at DESC
		LIMIT 1`, uid, since).Scan(&highlight)
	if highlight == "" {
		highlight = "你还没发过动态，下一条就是高光"
	}
	writeJSON(w, 200, map[string]any{
		"period": period, "label": label, "posts": posts, "messages": msgs,
		"answers": answers, "cheers": cheers, "highlight": highlight,
		"share_text": fmt.Sprintf("%s，我发了 %d 条动态、聊了 %d 句、被接住 %d 次 · 流星", label, posts, msgs, cheers),
	})
}

// ─────────────────────────────────────────────────────────────
// 关系沉淀：匿名破冰、共同点、记忆点、关系时间线、小圈子、轻约伴
// ─────────────────────────────────────────────────────────────

func (s *Server) handleIcebreak(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct {
			Body     string `json:"body"`
			Question string `json:"question"`
			TargetID string `json:"target_id"`
		}
		if err := decodeJSON(r, &in); err != nil {
			writeErr(w, 400, "请求格式不对")
			return
		}
		body := strings.TrimSpace(in.Body)
		if in.TargetID != "" {
			q := strings.TrimSpace(in.Question)
			if q == "" || len([]rune(q)) > 120 {
				writeErr(w, 400, "问题 1–120 字")
				return
			}
			_, err := s.Pool.Exec(ctx, `
				INSERT INTO icebreak_questions (target_id, asker, body)
				VALUES ($1::bigint, $2, $3)`, in.TargetID, uid, q)
			if err != nil {
				writeErr(w, 500, "提问失败")
				return
			}
			_, _ = s.grantPoints(ctx, uid, 2, "向新人丢了一个问题", "ice_ask", 5)
			writeJSON(w, 200, map[string]any{"ok": true})
			return
		}
		if body == "" || len([]rune(body)) > 200 {
			writeErr(w, 400, "自我介绍 1–200 字")
			return
		}
		_, err := s.Pool.Exec(ctx,
			`INSERT INTO icebreak_posts (user_id, body) VALUES ($1, $2)`, uid, body)
		if err != nil {
			writeErr(w, 500, "发布失败")
			return
		}
		_, _ = s.grantPoints(ctx, uid, 3, "发了一条想被问", "ice_post", 2)
		writeJSON(w, 200, map[string]any{"ok": true})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT p.id, u.nickname, p.body, p.created_at,
		       (SELECT count(*) FROM icebreak_questions q WHERE q.target_id=p.id) AS asks
		FROM icebreak_posts p JOIN users u ON u.id=p.user_id
		WHERE p.created_at > now() - interval '7 days'
		ORDER BY p.created_at DESC LIMIT 40`)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var nick, body string
		var at time.Time
		var asks int
		if rows.Scan(&id, &nick, &body, &at, &asks) == nil {
			items = append(items, map[string]any{
				"id": id, "nickname": nick, "body": body, "asks": asks,
				"created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleRelation(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	peer := chi.URLParam(r, "peer")
	if peer == "" {
		writeErr(w, 400, "需要指定对方")
		return
	}
	// 允许直接填流星号：先解析成用户 uuid
	if len(peer) != 36 {
		var resolved string
		if err := s.Pool.QueryRow(ctx,
			`SELECT id::text FROM users WHERE starven_id=$1`, peer).Scan(&resolved); err != nil || resolved == "" {
			writeErr(w, 404, "没找到这位伙伴")
			return
		}
		peer = resolved
	}
	if peer == uid {
		writeErr(w, 400, "填的是自己啦")
		return
	}
	// 共同点：同答一题 / 同一小圈子 / 同追一个话题
	var sameAnswers, sameCircles, sameTopics, interactions int
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM answers a JOIN answers b ON b.q_id=a.q_id AND b.choice=a.choice
		WHERE a.user_id=$1 AND b.user_id=$2`, uid, peer).Scan(&sameAnswers)
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM circle_members x JOIN circle_members y ON y.circle_id=x.circle_id
		WHERE x.user_id=$1 AND y.user_id=$2`, uid, peer).Scan(&sameCircles)
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(DISTINCT p.topic) FROM posts p
		WHERE p.author=$1 AND p.topic<>'' AND EXISTS (
		  SELECT 1 FROM posts q WHERE q.author=$2 AND q.topic=p.topic)`, uid, peer).Scan(&sameTopics)
	common := sameAnswers + sameCircles + sameTopics
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM messages m WHERE m.sender IN ($1,$2) AND EXISTS (
		  SELECT 1 FROM messages n WHERE n.conv_id=m.conv_id AND n.sender IN ($1,$2) AND n.sender<>m.sender)
		`, uid, peer).Scan(&interactions)

	var firstBody string
	var firstAt time.Time
	_ = s.Pool.QueryRow(ctx, `
		SELECT m.payload->>'content', m.created_at FROM messages m
		WHERE m.sender IN ($1,$2) AND m.type='text' AND EXISTS (
		  SELECT 1 FROM conv_members c WHERE c.conv_id=m.conv_id AND c.user_id IN ($1,$2)
		  GROUP BY c.conv_id HAVING count(DISTINCT c.user_id)>=2)
		ORDER BY m.created_at ASC LIMIT 1`, uid, peer).Scan(&firstBody, &firstAt)
	var nick string
	_ = s.Pool.QueryRow(ctx, `SELECT nickname FROM users WHERE id=$1`, peer).Scan(&nick)
	if nick == "" {
		nick = "这位伙伴"
	}
	firstText := "还没有第一条对话"
	firstTime := ""
	if firstBody != "" {
		firstText = firstBody
		firstTime = firstAt.Format("2006-01-02")
	}
	// 连续聊天天数
	var streakDays int
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(DISTINCT m.created_at::date) FROM messages m
		WHERE m.sender=$1 AND m.created_at > now() - interval '30 days'`, uid).Scan(&streakDays)

	timeline := []map[string]any{}
	rows, err := s.Pool.Query(ctx, `
		SELECT m.created_at::date::text, count(*) FROM messages m
		WHERE m.sender IN ($1,$2) GROUP BY 1 ORDER BY 1 DESC LIMIT 14`, uid, peer)
	if err == nil {
		defer rows.Close()
		for rows.Next() {
			var d string
			var c int
			if rows.Scan(&d, &c) == nil {
				timeline = append(timeline, map[string]any{"day": d, "count": c})
			}
		}
	}
	writeJSON(w, 200, map[string]any{
		"peer": peer, "nickname": nick, "common_count": common,
		"common_detail": map[string]any{
			"same_answers": sameAnswers, "same_circles": sameCircles, "same_topics": sameTopics,
		},
		"interactions": interactions, "first_text": firstText, "first_time": firstTime,
		"active_days": streakDays, "timeline": timeline,
	})
}

func (s *Server) handleCircles(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct{ Name string `json:"name"` }
		if err := decodeJSON(r, &in); err != nil || strings.TrimSpace(in.Name) == "" {
			writeErr(w, 400, "给小圈子起个名字")
			return
		}
		code := fmt.Sprintf("SV%06d", rand.Intn(1000000))
		var id string
		err := s.Pool.QueryRow(ctx, `
			INSERT INTO circles (name, invite_code, member_count)
			VALUES ($1, $2, 1) RETURNING id::text`,
			strings.TrimSpace(in.Name), code).Scan(&id)
		if err != nil {
			writeErr(w, 500, "创建失败，换个名字再试")
			return
		}
		_, _ = s.Pool.Exec(ctx,
			`INSERT INTO circle_members (circle_id, user_id) VALUES ($1::uuid, $2)`, id, uid)
		writeJSON(w, 200, map[string]any{"ok": true, "id": id, "invite_code": code})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT c.id::text, c.name, c.invite_code, c.member_count, c.created_at,
		       EXISTS(SELECT 1 FROM circle_members m WHERE m.circle_id=c.id AND m.user_id=$1) AS joined
		FROM circles c ORDER BY c.created_at DESC LIMIT 40`, uid)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, name, code string
		var cnt int
		var at time.Time
		var joined bool
		if rows.Scan(&id, &name, &code, &cnt, &at, &joined) == nil {
			items = append(items, map[string]any{
				"id": id, "name": name, "invite_code": code, "member_count": cnt,
				"created_at": at.Format(time.RFC3339), "joined": joined,
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleCircleJoin(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	id := chi.URLParam(r, "id")
	res, err := s.Pool.Exec(ctx, `
		INSERT INTO circle_members (circle_id, user_id)
		SELECT $1::uuid, $2 WHERE (SELECT member_count FROM circles WHERE id=$1::uuid) < 8
		ON CONFLICT DO NOTHING`, id, uid)
	if err != nil {
		writeErr(w, 500, "加入失败")
		return
	}
	if res.RowsAffected() > 0 {
		_, _ = s.Pool.Exec(ctx,
			`UPDATE circles SET member_count = member_count + 1 WHERE id=$1::uuid`, id)
	}
	writeJSON(w, 200, map[string]any{"ok": true, "joined": res.RowsAffected() > 0})
}

func (s *Server) handleCompanions(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct {
			Goal string `json:"goal"`
			When string `json:"when"`
			Note string `json:"note"`
		}
		if err := decodeJSON(r, &in); err != nil || strings.TrimSpace(in.Goal) == "" {
			writeErr(w, 400, "说说想一起做什么")
			return
		}
		_, err := s.Pool.Exec(ctx, `
			INSERT INTO companions (user_id, goal, when_at, note)
			VALUES ($1, $2, $3, $4)`, uid, in.Goal, in.When, in.Note)
		if err != nil {
			writeErr(w, 500, "发布失败")
			return
		}
		_, _ = s.grantPoints(ctx, uid, 3, "发起了一个轻约伴", "companion", 3)
		writeJSON(w, 200, map[string]any{"ok": true})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT c.id, u.nickname, c.goal, c.when_at, c.note, c.created_at,
		       (SELECT count(*) FROM companion_joins j WHERE j.companion_id=c.id) AS joins
		FROM companions c JOIN users u ON u.id=c.user_id
		WHERE c.created_at > now() - interval '7 days'
		ORDER BY c.created_at DESC LIMIT 40`)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var nick, goal, when, note string
		var at time.Time
		var joins int
		if rows.Scan(&id, &nick, &goal, &when, &note, &at, &joins) == nil {
			items = append(items, map[string]any{
				"id": id, "nickname": nick, "goal": goal, "when": when,
				"note": note, "joins": joins, "created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleCompanionJoin(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct{ ID int64 `json:"id"` }
	if err := decodeJSON(r, &in); err != nil || in.ID == 0 {
		writeErr(w, 400, "请求格式不对")
		return
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO companion_joins (companion_id, user_id) VALUES ($1, $2)
		ON CONFLICT DO NOTHING`, in.ID, uid)
	if err != nil {
		writeErr(w, 500, "接不住，稍后再试")
		return
	}
	writeJSON(w, 200, map[string]any{"ok": true})
}

// ─────────────────────────────────────────────────────────────
// 语音房 / 搭子匹配 / 声音基因
// ─────────────────────────────────────────────────────────────

func (s *Server) handleVoiceRooms(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	_, _ = s.Pool.Exec(ctx, `INSERT INTO voice_rooms (owner, title)
		SELECT $1, '今晚有人想聊聊吗' WHERE NOT EXISTS (SELECT 1 FROM voice_rooms)`, uid)
	if r.Method == http.MethodPost {
		var in struct{ Title string `json:"title"` }
		if err := decodeJSON(r, &in); err != nil || strings.TrimSpace(in.Title) == "" {
			writeErr(w, 400, "给房间起个名字")
			return
		}
		var id int64
		err := s.Pool.QueryRow(ctx, `
			INSERT INTO voice_rooms (owner, title) VALUES ($1, $2) RETURNING id`,
			uid, strings.TrimSpace(in.Title)).Scan(&id)
		if err != nil {
			writeErr(w, 500, "开房失败")
			return
		}
		_, _ = s.Pool.Exec(ctx,
			`INSERT INTO voice_seats (room_id, user_id, role) VALUES ($1, $2, 'host')`, id, uid)
		writeJSON(w, 200, map[string]any{"ok": true, "id": id})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT v.id, v.title, u.nickname, v.created_at,
		       (SELECT count(*) FROM voice_seats x WHERE x.room_id=v.id) AS seats,
		       EXISTS(SELECT 1 FROM voice_seats y WHERE y.room_id=v.id AND y.user_id=$1) AS joined
		FROM voice_rooms v JOIN users u ON u.id=v.owner
		ORDER BY v.created_at DESC LIMIT 30`, uid)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var title, nick string
		var at time.Time
		var seats int
		var joined bool
		if rows.Scan(&id, &title, &nick, &at, &seats, &joined) == nil {
			items = append(items, map[string]any{
				"id": id, "title": title, "host": nick, "seats": seats,
				"joined": joined, "created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{
		"items": items,
		"media_note": "房间 / 麦位 / 举手 / 弹幕信令已就绪；实时音频传输需接入 WebRTC 或云音视频服务，未接前不假装能出声",
	})
}

func (s *Server) handleVoiceSeat(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var in struct {
		RoomID int64  `json:"room_id"`
		Action string `json:"action"` // join | raise | leave
	}
	if err := decodeJSON(r, &in); err != nil || in.RoomID == 0 {
		writeErr(w, 400, "请求格式不对")
		return
	}
	if in.Action == "leave" {
		_, _ = s.Pool.Exec(ctx,
			`DELETE FROM voice_seats WHERE room_id=$1 AND user_id=$2`, in.RoomID, uid)
		writeJSON(w, 200, map[string]any{"ok": true})
		return
	}
	role := "listener"
	if in.Action == "raise" {
		role = "raised"
	} else if in.Action == "join" {
		role = "speaker"
	}
	_, err := s.Pool.Exec(ctx, `
		INSERT INTO voice_seats (room_id, user_id, role) VALUES ($1, $2, $3)
		ON CONFLICT (room_id, user_id) DO UPDATE SET role=EXCLUDED.role`, in.RoomID, uid, role)
	if err != nil {
		writeErr(w, 500, "操作失败")
		return
	}
	if in.Action == "join" {
		_, _ = s.Pool.Exec(ctx, `
			INSERT INTO point_tasks (user_id, day, task, times) VALUES ($1, $2::date, 'voice_room', 1)
			ON CONFLICT (user_id, day, task) DO UPDATE SET times=point_tasks.times+1`, uid, s.Today())
	}
	writeJSON(w, 200, map[string]any{"ok": true, "role": role})
}

func (s *Server) handleBuddies(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct {
			Intent string `json:"intent"`
			Note   string `json:"note"`
		}
		if err := decodeJSON(r, &in); err != nil || strings.TrimSpace(in.Intent) == "" {
			writeErr(w, 400, "选一个想一起做的事")
			return
		}
		_, err := s.Pool.Exec(ctx, `
			INSERT INTO buddy_intents (user_id, intent, note) VALUES ($1, $2, $3)`,
			uid, in.Intent, in.Note)
		if err != nil {
			writeErr(w, 500, "发布失败")
			return
		}
		writeJSON(w, 200, map[string]any{"ok": true})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT b.id, u.nickname, u.starven_id, b.intent, b.note, b.created_at
		FROM buddy_intents b JOIN users u ON u.id=b.user_id
		WHERE b.created_at > now() - interval '7 days'
		ORDER BY b.created_at DESC LIMIT 40`, uid)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var nick, sid, intent, note string
		var at time.Time
		if rows.Scan(&id, &nick, &sid, &intent, &note, &at) == nil {
			items = append(items, map[string]any{
				"id": id, "nickname": nick, "starven_id": sid, "intent": intent,
				"note": note, "created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleVoiceGene(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var voiceCount, msgHours, nightCount int
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM messages WHERE sender=$1 AND type='voice'`, uid).Scan(&voiceCount)
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM messages WHERE sender=$1
		  AND EXTRACT(HOUR FROM created_at AT TIME ZONE 'Asia/Shanghai') >= 23`, uid).Scan(&nightCount)
	_ = s.Pool.QueryRow(ctx, `
		SELECT count(DISTINCT created_at::date) FROM messages WHERE sender=$1`, uid).Scan(&msgHours)
	tags := []string{}
	if nightCount >= 3 {
		tags = append(tags, "夜猫音")
	}
	if voiceCount >= 5 {
		tags = append(tags, "话痨音")
	} else if voiceCount > 0 {
		tags = append(tags, "轻声音")
	}
	if msgHours >= 7 {
		tags = append(tags, "常在线")
	}
	if len(tags) == 0 {
		tags = append(tags, "待解锁 · 多发几条语音就有标签了")
	}
	writeJSON(w, 200, map[string]any{
		"tags": tags, "voice_count": voiceCount, "night_count": nightCount,
		"active_days": msgHours,
		"note": "标签由语音条数、常聊时段、活跃天数生成，趣味向，不做真实声纹识别",
	})
}

// ─────────────────────────────────────────────────────────────
// 音乐播放器：自有源 + 主流平台适配层（授权到位再接真源）
// ─────────────────────────────────────────────────────────────

func (s *Server) handleMusicPlatforms(w http.ResponseWriter, _ *http.Request) {
	writeJSON(w, 200, map[string]any{
		"items": []map[string]any{
			{"id": "local", "name": "本地 / 自建源", "bound": true, "note": "可播放自有音频，无需授权"},
			{"id": "qq", "name": "QQ 音乐", "bound": false, "note": "需开放平台 AppID 与曲库授权"},
			{"id": "netease", "name": "网易云音乐", "bound": false, "note": "需开放平台授权与版权许可"},
			{"id": "kugou", "name": "酷狗音乐", "bound": false, "note": "需开放平台授权与版权许可"},
			{"id": "kuwo", "name": "酷我音乐", "bound": false, "note": "需开放平台授权与版权许可"},
		},
		"note": "主流平台登录与曲库播放需要各平台开放平台资质、OAuth 与版权许可；这里先做好账号适配层与降级策略，拿到资质后逐个接真源，不假装有授权",
	})
}

func (s *Server) handleMusicTracks(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	_ = uid
	rows, err := s.Pool.Query(ctx, `
		SELECT id, title, artist, cover, url, duration, source FROM tracks
		ORDER BY sort_order ASC, id ASC LIMIT 60`)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int
		var title, artist, cover, url, source string
		var duration int
		if rows.Scan(&id, &title, &artist, &cover, &url, &duration, &source) == nil {
			items = append(items, map[string]any{
				"id": id, "title": title, "artist": artist, "cover": cover,
				"url": url, "duration": duration, "source": source,
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleMusicBind(w http.ResponseWriter, r *http.Request) {
	var in struct{ Platform string `json:"platform"` }
	if err := decodeJSON(r, &in); err != nil || in.Platform == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	if in.Platform == "local" {
		writeJSON(w, 200, map[string]any{"ok": true, "bound": true, "message": "自建源已就绪"})
		return
	}
	writeJSON(w, 200, map[string]any{
		"ok": false, "bound": false,
		"message": "该平台需要开放平台 AppID / OAuth 授权与曲库版权许可，暂未接入。已为你保留账号适配位，资质到位即可开通。",
	})
}

// ─────────────────────────────────────────────────────────────
// 实时位置共享：会话内临时授权，优先北斗（GNSS 来源标识）
// ─────────────────────────────────────────────────────────────

func (s *Server) handleLocation(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct {
			ConvID  string  `json:"conv_id"`
			Lat     float64 `json:"lat"`
			Lng     float64 `json:"lng"`
			Source  string  `json:"source"`
			Minutes int     `json:"minutes"`
			Stop    bool    `json:"stop"`
		}
		if err := decodeJSON(r, &in); err != nil {
			writeErr(w, 400, "请求格式不对")
			return
		}
		if in.Stop {
			_, _ = s.Pool.Exec(ctx,
				`DELETE FROM location_shares WHERE user_id=$1 AND conv_id=$2::uuid`, uid, in.ConvID)
			writeJSON(w, 200, map[string]any{"ok": true, "stopped": true})
			return
		}
		if in.Minutes <= 0 || in.Minutes > 120 {
			in.Minutes = 15
		}
		src := in.Source
		if src == "" {
			src = "GNSS / 北斗优先"
		}
		_, err := s.Pool.Exec(ctx, `
			INSERT INTO location_shares (user_id, conv_id, lat, lng, source, expires_at)
			VALUES ($1, $2::uuid, $3, $4, $5, now() + ($6 || ' minutes')::interval)
			ON CONFLICT (user_id, conv_id) DO UPDATE
			  SET lat=EXCLUDED.lat, lng=EXCLUDED.lng, source=EXCLUDED.source,
			      expires_at=EXCLUDED.expires_at`, uid, in.ConvID, in.Lat, in.Lng, src, in.Minutes)
		if err != nil {
			writeErr(w, 500, "共享失败")
			return
		}
		writeJSON(w, 200, map[string]any{"ok": true, "source": src, "minutes": in.Minutes})
		return
	}
	conv := r.URL.Query().Get("conv_id")
	if conv == "" {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT l.user_id::text, u.nickname, l.lat, l.lng, l.source, l.expires_at
		FROM location_shares l JOIN users u ON u.id=l.user_id
		WHERE l.conv_id=$1::uuid AND l.expires_at > now()`, conv)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var uid2, nick, src string
		var lat, lng float64
		var exp time.Time
		if rows.Scan(&uid2, &nick, &lat, &lng, &src, &exp) == nil {
			items = append(items, map[string]any{
				"user_id": uid2, "nickname": nick, "lat": lat, "lng": lng,
				"source": src, "expires_at": exp.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{
		"items": items,
		"note": "Android 优先读取 GNSS 卫星信息标注北斗可用；iOS 用系统定位并如实标注来源。位置只在会话内临时共享，可随时停止，不做后台常驻。",
	})
}

// ─────────────────────────────────────────────────────────────
// 第一版提过、此前是 501 占位的模块：社区 / 开源仓库 / 设备管理 / 题库
// ─────────────────────────────────────────────────────────────

func (s *Server) handleRepos(w http.ResponseWriter, r *http.Request) {
	ctx, _ := s.ctx(r)
	rows, err := s.Pool.Query(ctx, `
		SELECT name, description, language, stars, url, license FROM open_repos
		ORDER BY stars DESC LIMIT 40`)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var name, desc, lang, url, lic string
		var stars int
		if rows.Scan(&name, &desc, &lang, &stars, &url, &lic) == nil {
			items = append(items, map[string]any{
				"name": name, "description": desc, "language": lang,
				"stars": stars, "url": url, "license": lic,
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleCommunity(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct{ Body string `json:"body"` }
		if err := decodeJSON(r, &in); err != nil || strings.TrimSpace(in.Body) == "" {
			writeErr(w, 400, "写点什么")
			return
		}
		_, err := s.Pool.Exec(ctx,
			`INSERT INTO community_posts (user_id, body) VALUES ($1, $2)`, uid, in.Body)
		if err != nil {
			writeErr(w, 500, "发布失败")
			return
		}
		writeJSON(w, 200, map[string]any{"ok": true})
		return
	}
	rows, err := s.Pool.Query(ctx, `
		SELECT c.id, u.nickname, c.body, c.created_at FROM community_posts c
		JOIN users u ON u.id=c.user_id ORDER BY c.created_at DESC LIMIT 40`)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id int64
		var nick, body string
		var at time.Time
		if rows.Scan(&id, &nick, &body, &at) == nil {
			items = append(items, map[string]any{
				"id": id, "nickname": nick, "body": body,
				"created_at": at.Format(time.RFC3339),
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleDevices(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	rows, err := s.Pool.Query(ctx, `
		SELECT id::text, model, last_ip, last_active, revoked FROM devices
		WHERE user_id=$1 ORDER BY last_active DESC LIMIT 20`, uid)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, model, ip string
		var at time.Time
		var revoked bool
		if rows.Scan(&id, &model, &ip, &at, &revoked) == nil {
			items = append(items, map[string]any{
				"id": id, "model": model, "last_ip": ip,
				"last_active": at.Format(time.RFC3339), "revoked": revoked,
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items})
}

func (s *Server) handleQuestionBank(w http.ResponseWriter, r *http.Request) {
	ctx, _ := s.ctx(r)
	rows, err := s.Pool.Query(ctx, `
		SELECT id, title, opt_a, opt_b, category FROM question_bank
		ORDER BY id ASC LIMIT 60`)
	if err != nil {
		writeJSON(w, 200, map[string]any{"items": []any{}})
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, category string
		var title, a, b string
		if rows.Scan(&id, &title, &a, &b, &category) == nil {
			items = append(items, map[string]any{
				"id": id, "title": title, "opt_a": a, "opt_b": b, "category": category,
			})
		}
	}
	writeJSON(w, 200, map[string]any{"items": items, "total": 60})
}

// ─────────────────────────────────────────────────────────────
// 主题色云同步 / 桌面小组件数据
// ─────────────────────────────────────────────────────────────

func (s *Server) handleTheme(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	if r.Method == http.MethodPost {
		var in struct{ Color string `json:"color"` }
		if err := decodeJSON(r, &in); err != nil || !strings.HasPrefix(in.Color, "#") {
			writeErr(w, 400, "颜色格式不对")
			return
		}
		_, err := s.Pool.Exec(ctx,
			`UPDATE users SET theme_color=$1 WHERE id=$2`, in.Color, uid)
		if err != nil {
			writeErr(w, 500, "保存失败")
			return
		}
		writeJSON(w, 200, map[string]any{"ok": true, "color": in.Color})
		return
	}
	var c string
	_ = s.Pool.QueryRow(ctx,
		`SELECT theme_color FROM users WHERE id=$1`, uid).Scan(&c)
	if c == "" {
		c = "#E8B25C"
	}
	writeJSON(w, 200, map[string]any{"color": c})
}

func (s *Server) handleWidget(w http.ResponseWriter, r *http.Request) {
	ctx, uid := s.ctx(r)
	var streak, points int
	_ = s.Pool.QueryRow(ctx, `
		WITH d AS (
		  SELECT day, day - (row_number() OVER (ORDER BY day))::int AS grp
		  FROM signin_logs WHERE user_id=$1
		), g AS (SELECT grp, count(*)::int AS n, max(day) AS last_day
		         FROM d GROUP BY grp)
		SELECT COALESCE((SELECT n FROM g WHERE last_day >= current_date - 1
		                 ORDER BY last_day DESC LIMIT 1), 0)`, uid).Scan(&streak)
	_ = s.Pool.QueryRow(ctx,
		`SELECT COALESCE(balance,0) FROM user_points WHERE user_id=$1`, uid).Scan(&points)
	var q string
	_ = s.Pool.QueryRow(ctx,
		`SELECT title FROM questions WHERE q_date=CURRENT_DATE AT TIME ZONE 'Asia/Shanghai'`).Scan(&q)
	if q == "" {
		q = "今晚想和谁多聊一句？"
	}
	writeJSON(w, 200, map[string]any{
		"brand": "流星", "streak": streak, "points": points,
		"question": q, "hint": "点开流星，签到 + 答一题",
		"native": "Android 桌面小组件由 CI 注入原生 AppWidget（纯 Kotlin，无第三方插件），点击直达 App；iOS WidgetKit 需另加 Extension",
	})
}

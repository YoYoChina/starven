package app

import (
	"context"
	"errors"
	"fmt"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
)

// 官方兜底题库：内测先放 12 题，按当年第几天取模，保证每天一定有题、
// 用户永远不用面对空白输入框。完整 60 题在后续版本补。
var officialPool = []struct{ Title, A, B string }{
	{"周末拍摄，室内剪片 vs 滨海公园躲猫猫？", "室内剪片", "滨海公园躲猫猫"},
	{"做视频，先想脚本还是先开机？", "先想脚本", "先开机再说"},
	{"流星下一期想拍什么？", "数码测评", "微综艺"},
	{"剪片时你更受不了？", "素材没拍够", "BGM 选不出来"},
	{"周更还是随缘更？", "周更", "随缘更"},
	{"群聊里你更像？", "第一个接话的", "默默看完的"},
	{"手机端玩 MC，你更爱？", "盖房子", "下矿"},
	{"拍摄日午饭怎么解决？", "盒饭就地解决", "必须找家店"},
	{"封面标题党一点还是老实一点？", "标题党一点", "老实一点"},
	{"深夜灵感来了？", "立刻记下来", "睡醒再说"},
	{"设备升级，先换？", "相机", "电脑"},
	{"一期视频做完最想干的事？", "立刻看成片", "先躺半小时"},
}

func (s *Server) ensureToday(ctx context.Context) (map[string]any, error) {
	day := s.Today()
	pick := officialPool[(time.Now().In(cst).YearDay()-1)%len(officialPool)]

	var id, title, a, b string
	err := s.Pool.QueryRow(ctx, `
		INSERT INTO questions (q_date, type, title, opt_a, opt_b, is_official)
		VALUES ($1::date, 'binary', $2, $3, $4, true)
		ON CONFLICT (q_date) DO NOTHING
		RETURNING id::text, title, opt_a, opt_b`,
		day, pick.Title, pick.A, pick.B).Scan(&id, &title, &a, &b)
	if errors.Is(err, pgx.ErrNoRows) {
		err = s.Pool.QueryRow(ctx, `
			SELECT id::text, title, opt_a, opt_b FROM questions WHERE q_date=$1::date`, day).
			Scan(&id, &title, &a, &b)
	}
	if err != nil {
		return nil, err
	}
	return map[string]any{
		"id": id, "date": day, "type": "binary",
		"title": title, "opt_a": a, "opt_b": b,
		"is_official": true,
	}, nil
}

func (s *Server) counts(ctx context.Context, qID string) (int, int) {
	var a, b int
	rows, err := s.Pool.Query(ctx, `
		SELECT choice, count(*) FROM answers WHERE q_id=$1 GROUP BY choice`, qID)
	if err != nil {
		return 0, 0
	}
	defer rows.Close()
	for rows.Next() {
		var c string
		var n int
		_ = rows.Scan(&c, &n)
		if c == "A" {
			a = n
		} else {
			b = n
		}
	}
	return a, b
}

// ── GET /api/pulse/today ─────────────────────────────────
func (s *Server) handleToday(w http.ResponseWriter, r *http.Request) {
	q, err := s.ensureToday(r.Context())
	if err != nil {
		writeErr(w, 500, "今日一问加载失败")
		return
	}
	a, b := s.counts(r.Context(), q["id"].(string))
	var my string
	_ = s.Pool.QueryRow(r.Context(), `
		SELECT choice FROM answers WHERE q_id=$1 AND user_id=$2`,
		q["id"], userID(r)).Scan(&my)
	q["a_count"], q["b_count"] = a, b
	q["my_choice"] = my
	writeJSON(w, 200, q)
}

// ── POST /api/pulse/answer ───────────────────────────────
func (s *Server) handleAnswer(w http.ResponseWriter, r *http.Request) {
	var in struct {
		QID    string `json:"q_id"`
		Choice string `json:"choice"`
		Remark string `json:"remark"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	if in.Choice != "A" && in.Choice != "B" {
		writeErr(w, 400, "只能选 A 或 B")
		return
	}
	if len(in.Remark) > 200 {
		in.Remark = in.Remark[:200]
	}
	ctx := r.Context()
	uid := userID(r)

	var qTitle string
	if err := s.Pool.QueryRow(ctx,
		`SELECT title FROM questions WHERE id=$1`, in.QID).Scan(&qTitle); err != nil {
		writeErr(w, 404, "题目不存在")
		return
	}

	_, err := s.Pool.Exec(ctx, `
		INSERT INTO answers (q_id, user_id, choice, remark)
		VALUES ($1,$2,$3,$4)
		ON CONFLICT (q_id, user_id)
		DO UPDATE SET choice=EXCLUDED.choice, remark=EXCLUDED.remark,
		              created_at=now()`,
		in.QID, uid, in.Choice, in.Remark)
	if err != nil {
		writeErr(w, 500, "提交失败")
		return
	}

	_, _ = s.grantPoints(ctx, uid, 2, "答今日一问", "answer", 1)

	a, b := s.counts(ctx, in.QID)
	same := a
	if in.Choice == "B" {
		same = b
	}
	if same > 1 {
		s.notifySameChoice(ctx, in.QID, in.Choice, uid, qTitle)
	}

	writeJSON(w, 200, map[string]any{
		"a_count": a, "b_count": b,
		"same_count": same - 1,
		"choice":     in.Choice,
	})
}

// 给选了同一答案的其他伙伴推「有人和你同频」，走统一的合并/频控规则。
func (s *Server) notifySameChoice(ctx context.Context, qID, choice, excludeUID, title string) {
	rows, err := s.Pool.Query(ctx, `
		SELECT user_id::text FROM answers
		WHERE q_id=$1 AND choice=$2 AND user_id<>$3`, qID, choice, excludeUID)
	if err != nil {
		return
	}
	defer rows.Close()
	ids := []string{}
	for rows.Next() {
		var u string
		_ = rows.Scan(&u)
		ids = append(ids, u)
	}
	for _, u := range ids {
		s.pushNotify(ctx, u, "same",
			fmt.Sprintf("same:%s:%s", qID, choice),
			"有人和你同频 · "+title)
	}
}

// ── GET /api/pulse/answers?q_id=xxx ──────────────────────
func (s *Server) handleAnswers(w http.ResponseWriter, r *http.Request) {
	qID := r.URL.Query().Get("q_id")
	rows, err := s.Pool.Query(r.Context(), `
		SELECT a.id::text, a.choice, a.remark, a.user_id::text, u.nickname
		FROM answers a JOIN users u ON u.id = a.user_id
		WHERE a.q_id=$1 AND a.remark <> ''
		ORDER BY a.created_at DESC LIMIT 50`, qID)
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, choice, remark, uid, nick string
		_ = rows.Scan(&id, &choice, &remark, &uid, &nick)
		items = append(items, map[string]any{
			"id": id, "choice": choice, "remark": remark,
			"user_id": uid, "nickname": nick,
		})
	}
	writeJSON(w, 200, items)
}

// ── POST /api/pulse/cheer ────────────────────────────────
// 「接住」别人的一句话 → 给对方推「有人接住了你的话」。
func (s *Server) handleCheer(w http.ResponseWriter, r *http.Request) {
	var in struct {
		AnswerID string `json:"answer_id"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	ctx := r.Context()
	var author, remark string
	err := s.Pool.QueryRow(ctx, `
		SELECT user_id::text, remark FROM answers WHERE id=$1`, in.AnswerID).
		Scan(&author, &remark)
	if errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 404, "这条内容不存在")
		return
	}
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	me := userID(r)
	if author == me {
		writeJSON(w, 200, map[string]any{"ok": true, "self": true})
		return
	}
	s.pushNotify(ctx, author, "reply",
		fmt.Sprintf("reply:%s:%s", in.AnswerID, me),
		"有人接住了你的话")
	writeJSON(w, 200, map[string]any{"ok": true})
}

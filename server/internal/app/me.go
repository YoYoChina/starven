package app

import (
	"errors"
	"net/http"
	"strings"
	"time"

	"github.com/jackc/pgx/v5"
)

// 会员两档：基础 / 高级；积分可兑换，30 天有效期。
// 积分获取第一批先开每日签到（+10），后续批次接互动、发帖、语音房等。
const (
	costBasic = 300
	costPro   = 900
)

// GET /api/me/points —— 积分、会员档位、今日是否已签到、流星号下次可改时间
func (s *Server) handlePoints(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()

	var balance int
	if err := s.Pool.QueryRow(ctx,
		`SELECT balance FROM user_points WHERE user_id=$1`, uid).Scan(&balance); err != nil &&
		!errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 500, "积分查询失败")
		return
	}

	var tier string
	if err := s.Pool.QueryRow(ctx, `
		SELECT CASE WHEN expires_at IS NOT NULL AND expires_at < now() THEN 'free'
		            ELSE tier END
		FROM memberships WHERE user_id=$1`, uid).Scan(&tier); err != nil &&
		!errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 500, "会员查询失败")
		return
	}
	if tier == "" {
		tier = "free"
	}

	var signed int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM signin_logs WHERE user_id=$1 AND day=$2::date`,
		uid, s.Today()).Scan(&signed)

	var next string
	_ = s.Pool.QueryRow(ctx, `
		SELECT (starven_id_changed_at + interval '30 days')::date::text
		FROM users WHERE id=$1 AND starven_id_changed_at IS NOT NULL`,
		uid).Scan(&next)

	var tierExpire string
	_ = s.Pool.QueryRow(ctx, `
		SELECT COALESCE(expires_at::text, '') FROM memberships WHERE user_id=$1`,
		uid).Scan(&tierExpire)

	var streak int
	_ = s.Pool.QueryRow(ctx, `
		WITH d AS (
		  SELECT day, day - (row_number() OVER (ORDER BY day))::int AS grp
		  FROM signin_logs WHERE user_id=$1
		), g AS (SELECT grp, count(*)::int AS n, max(day) AS last_day
		         FROM d GROUP BY grp)
		SELECT COALESCE((SELECT n FROM g WHERE last_day >= current_date - 1
		                 ORDER BY last_day DESC LIMIT 1), 0)`, uid).Scan(&streak)

	writeJSON(w, 200, map[string]any{
		"points":            balance,
		"tier":              tier,
		"checked_in":        signed > 0,
		"streak":            streak,
		"tier_expires_at":   tierExpire,
		"media_cap_mb":      s.mediaCapFor(ctx, uid) >> 20,
		"call_seat_limit":   s.callSeatLimit(ctx, uid),
		"next_id_change_at": next,
		"cost_basic":        costBasic,
		"cost_pro":          costPro,
	})
}

// POST /api/me/checkin —— 每日签到，一天一次，+10 积分
func (s *Server) handleCheckin(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()
	const gained = 10

	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		writeErr(w, 500, "签到失败")
		return
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var day string
	err = tx.QueryRow(ctx, `
		INSERT INTO signin_logs (user_id, day, gained)
		VALUES ($1, $2::date, $3)
		ON CONFLICT (user_id, day) DO NOTHING
		RETURNING day::text`, uid, s.Today(), gained).Scan(&day)
	if errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 409, "今天已经签过到了")
		return
	}
	if err != nil {
		writeErr(w, 500, "签到失败")
		return
	}

	var balance int
	if err = tx.QueryRow(ctx, `
		INSERT INTO user_points (user_id, balance) VALUES ($1, $2)
		ON CONFLICT (user_id) DO UPDATE
		  SET balance = user_points.balance + EXCLUDED.balance, updated_at = now()
		RETURNING balance`, uid, gained).Scan(&balance); err != nil {
		writeErr(w, 500, "积分入账失败")
		return
	}
	if _, err = tx.Exec(ctx, `
		INSERT INTO point_logs (user_id, delta, reason) VALUES ($1, $2, '每日签到')`,
		uid, gained); err != nil {
		writeErr(w, 500, "积分流水失败")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		writeErr(w, 500, "签到失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"points": balance, "gained": gained, "day": day,
	})
}

// POST /api/me/member/redeem —— 积分兑换会员
func (s *Server) handleRedeem(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Tier string `json:"tier"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	cost := 0
	switch strings.ToLower(strings.TrimSpace(in.Tier)) {
	case "basic":
		cost = costBasic
	case "pro":
		cost = costPro
	default:
		writeErr(w, 400, "只能兑换 basic 或 pro")
		return
	}
	tier := strings.ToLower(strings.TrimSpace(in.Tier))
	uid, ctx := userID(r), r.Context()

	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		writeErr(w, 500, "兑换失败")
		return
	}
	defer func() { _ = tx.Rollback(ctx) }()

	var balance int
	err = tx.QueryRow(ctx, `
		UPDATE user_points SET balance = balance - $2, updated_at = now()
		WHERE user_id=$1 AND balance >= $2
		RETURNING balance`, uid, cost).Scan(&balance)
	if errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 409, "积分不够，再多聊聊就有了")
		return
	}
	if err != nil {
		writeErr(w, 500, "兑换失败")
		return
	}
	if _, err = tx.Exec(ctx, `
		INSERT INTO memberships (user_id, tier, expires_at)
		VALUES ($1, $2, now() + interval '30 days')
		ON CONFLICT (user_id) DO UPDATE
		  SET tier = EXCLUDED.tier,
		      expires_at = now() + interval '30 days',
		      updated_at = now()`, uid, tier); err != nil {
		writeErr(w, 500, "会员开通失败")
		return
	}
	if _, err = tx.Exec(ctx, `
		INSERT INTO point_logs (user_id, delta, reason) VALUES ($1, $2, $3)`,
		uid, -cost, "兑换"+tier+"会员"); err != nil {
		writeErr(w, 500, "积分流水失败")
		return
	}
	if _, err = tx.Exec(ctx, `
		INSERT INTO member_history (user_id, tier, cost, expires_at)
		VALUES ($1, $2, $3, now() + interval '30 days')`,
		uid, tier, cost); err != nil {
		writeErr(w, 500, "会员记录失败")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		writeErr(w, 500, "兑换失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"points": balance, "tier": tier, "cost": cost,
	})
}

// PATCH /api/me/starven-id —— 流星号 30 天只能改一次
func (s *Server) handleChangeStarvenID(w http.ResponseWriter, r *http.Request) {
	var in struct {
		StarvenID string `json:"starven_id"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	sid := strings.ToUpper(strings.TrimSpace(in.StarvenID))
	if !starvenIDRe.MatchString(sid) {
		writeErr(w, 400, "流星号格式应为 SV- 加 6 位大写字母或数字")
		return
	}
	uid, ctx := userID(r), r.Context()

	var oldID, next string
	var changed bool
	err := s.Pool.QueryRow(ctx, `
		SELECT starven_id,
		       starven_id_changed_at IS NOT NULL,
		       COALESCE((starven_id_changed_at + interval '30 days')::date::text, '')
		FROM users WHERE id=$1`, uid).Scan(&oldID, &changed, &next)
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	if changed {
		var cooling bool
		_ = s.Pool.QueryRow(ctx, `
			SELECT (starven_id_changed_at + interval '30 days') > now()
			FROM users WHERE id=$1`, uid).Scan(&cooling)
		if cooling {
			writeErr(w, 409, "流星号 30 天内只能改一次，下次可改："+next)
			return
		}
	}
	if sid == oldID {
		writeErr(w, 400, "新流星号和现在的一样")
		return
	}
	var taken int
	_ = s.Pool.QueryRow(ctx,
		`SELECT count(*) FROM users WHERE starven_id=$1 AND id<>$2`, sid, uid).Scan(&taken)
	if taken > 0 {
		writeErr(w, 409, "这个流星号已经被占用了")
		return
	}

	tx, err := s.Pool.Begin(ctx)
	if err != nil {
		writeErr(w, 500, "修改失败")
		return
	}
	defer func() { _ = tx.Rollback(ctx) }()

	// 旧号进保护期，30 天内不会被别人抢注
	if _, err = tx.Exec(ctx, `
		INSERT INTO starven_id_history (old_id, user_id, protected_until)
		VALUES ($1, $2, now() + interval '30 days')
		ON CONFLICT (old_id) DO NOTHING`, oldID, uid); err != nil {
		writeErr(w, 500, "修改失败")
		return
	}
	var newID string
	err = tx.QueryRow(ctx, `
		UPDATE users SET starven_id=$1, starven_id_changed_at=now()
		WHERE id=$2 RETURNING starven_id`, sid, uid).Scan(&newID)
	if err != nil {
		writeErr(w, 500, "修改失败")
		return
	}
	if err = tx.Commit(ctx); err != nil {
		writeErr(w, 500, "修改失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"starven_id":     newID,
		"next_change_at": nextChangeDate(),
	})
}

func nextChangeDate() string {
	return time.Now().In(cst).AddDate(0, 0, 30).Format("2006-01-02")
}

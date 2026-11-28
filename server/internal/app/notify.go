package app

import (
	"context"
	"errors"
	"time"

	"github.com/jackc/pgx/v5"
)

// pushNotify 是「被接住的感觉」这条留存钩子的唯一出口。
// 规则：去重 → 每日上限 → 安静时段只入库不推送 → 独立开关。
// 目标是留住人，不是把人推跑，所以宁可少推。
func (s *Server) pushNotify(ctx context.Context, uid, category, refKey, text string) {
	var sameOn, replyOn bool
	var sameCap, replyCap, quietStart, quietEnd int
	err := s.Pool.QueryRow(ctx, `
		SELECT same_enabled, reply_enabled, same_cap, reply_cap, quiet_start, quiet_end
		FROM notify_rules WHERE user_id=$1`, uid).
		Scan(&sameOn, &replyOn, &sameCap, &replyCap, &quietStart, &quietEnd)
	if errors.Is(err, pgx.ErrNoRows) {
		sameOn, replyOn, sameCap, replyCap = true, true, 2, 5
		quietStart, quietEnd = 23, 8
		_, _ = s.Pool.Exec(ctx,
			`INSERT INTO notify_rules (user_id) VALUES ($1) ON CONFLICT DO NOTHING`, uid)
	} else if err != nil {
		return
	}

	enabled, capN := replyOn, replyCap
	if category == "same" {
		enabled, capN = sameOn, sameCap
	}
	if !enabled || capN <= 0 {
		return
	}

	// 同一件事只提醒一次（24 小时窗口，避开数据库时区差异）
	var dup int
	if err := s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM notify_log
		WHERE user_id=$1 AND ref_key=$2 AND created_at > now() - interval '24 hours'`,
		uid, refKey).Scan(&dup); err != nil {
		return
	}
	if dup > 0 {
		return
	}

	// 每日上限：超了只入库（以后做消息中心用），不再打扰
	var used int
	if err := s.Pool.QueryRow(ctx, `
		SELECT count(*) FROM notify_log
		WHERE user_id=$1 AND category=$2 AND created_at > now() - interval '24 hours'`,
		uid, category).Scan(&used); err != nil {
		return
	}

	h := time.Now().In(cst).Hour()
	quiet := false
	if quietStart > quietEnd {
		quiet = h >= quietStart || h < quietEnd // 跨午夜，如 23→8
	} else {
		quiet = h >= quietStart && h < quietEnd
	}
	willPush := !quiet && used < capN

	if _, err := s.Pool.Exec(ctx, `
		INSERT INTO notify_log (user_id, category, ref_key, text, pushed)
		VALUES ($1,$2,$3,$4,$5)
		ON CONFLICT DO NOTHING`, uid, category, refKey, text, willPush); err != nil {
		return
	}
	if willPush {
		s.Hub.Push(uid, map[string]any{
			"t": category, "text": text,
		})
	}
}

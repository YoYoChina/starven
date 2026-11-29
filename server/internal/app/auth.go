package app

import (
	"context"
	"crypto/rand"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"net/http"
	"regexp"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/golang-jwt/jwt/v5"
	"github.com/jackc/pgx/v5"
	"golang.org/x/crypto/bcrypt"
	"starven/server/internal/db"
)

type ctxKey string

const ctxUserID ctxKey = "uid"

var starvenIDRe = regexp.MustCompile(`^SV-[A-Z0-9]{6}$`)

func randomStarvenID() string {
	b := make([]byte, 4)
	_, _ = rand.Read(b)
	return "SV-" + strings.ToUpper(hex.EncodeToString(b))[:6]
}

func (s *Server) jwtKey() []byte { return []byte(s.Cfg.JWTSecret) }

func (s *Server) issueTokens(userID string) (string, string, error) {
	now := time.Now()
	mk := func(typ string, d time.Duration) (string, error) {
		return jwt.NewWithClaims(jwt.SigningMethodHS256, jwt.MapClaims{
			"sub": userID,
			"typ": typ,
			"iat": now.Unix(),
			"exp": now.Add(d).Unix(),
		}).SignedString(s.jwtKey())
	}
	a, err := mk("access", 2*time.Hour)
	if err != nil {
		return "", "", err
	}
	r, err := mk("refresh", 30*24*time.Hour)
	return a, r, err
}

func (s *Server) parseToken(tok string, want string) (string, error) {
	t, err := jwt.Parse(tok, func(t *jwt.Token) (any, error) {
		if _, ok := t.Method.(*jwt.SigningMethodHMAC); !ok {
			return nil, fmt.Errorf("非法签名算法")
		}
		return s.jwtKey(), nil
	})
	if err != nil || !t.Valid {
		return "", errors.New("令牌无效或已过期")
	}
	c, ok := t.Claims.(jwt.MapClaims)
	if !ok || c["typ"] != want {
		return "", errors.New("令牌类型不符")
	}
	sub, _ := c["sub"].(string)
	if sub == "" {
		return "", errors.New("令牌缺少主体")
	}
	return sub, nil
}

// auth 中间件：Bearer access_token → context 里放 user_id
func (s *Server) auth(next http.Handler) http.Handler {
	return http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		h := r.Header.Get("Authorization")
		if !strings.HasPrefix(h, "Bearer ") {
			writeErr(w, http.StatusUnauthorized, "请先登录")
			return
		}
		uid, err := s.parseToken(strings.TrimPrefix(h, "Bearer "), "access")
		if err != nil {
			writeErr(w, http.StatusUnauthorized, err.Error())
			return
		}
		next.ServeHTTP(w, r.WithContext(
			context.WithValue(r.Context(), ctxUserID, uid)))
	})
}

func userID(r *http.Request) string {
	v, _ := r.Context().Value(ctxUserID).(string)
	return v
}

func (s *Server) userBrief(uid string) map[string]any {
	var id, sid, nick, avatar string
	err := s.Pool.QueryRow(context.Background(),
		`SELECT id::text, starven_id, nickname, avatar FROM users WHERE id=$1`, uid).
		Scan(&id, &sid, &nick, &avatar)
	if err != nil {
		return map[string]any{}
	}
	return map[string]any{
		"id": id, "starven_id": sid, "nickname": nick, "avatar": avatar,
	}
}

// ── POST /api/auth/register ──────────────────────────────
func (s *Server) handleRegister(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Nickname  string `json:"nickname"`
		Password  string `json:"password"`
		StarvenID string `json:"starven_id"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	in.Nickname = strings.TrimSpace(in.Nickname)
	if in.Nickname == "" || len(in.Password) < 6 {
		writeErr(w, 400, "昵称不能为空，密码至少 6 位")
		return
	}
	sid := strings.ToUpper(strings.TrimSpace(in.StarvenID))
	if sid == "" {
		sid = randomStarvenID()
	} else if !starvenIDRe.MatchString(sid) {
		writeErr(w, 400, "流星号格式应为 SV- 加 6 位大写字母或数字")
		return
	}

	hash, err := bcrypt.GenerateFromPassword([]byte(in.Password), bcrypt.DefaultCost)
	if err != nil {
		writeErr(w, 500, "密码处理失败")
		return
	}

	ctx := r.Context()
	var uid string
	err = s.Pool.QueryRow(ctx, `
		INSERT INTO users (starven_id, nickname, pass_hash)
		VALUES ($1, $2, $3)
		ON CONFLICT (starven_id) DO NOTHING
		RETURNING id::text`, sid, in.Nickname, string(hash)).Scan(&uid)
	if errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 409, "这个流星号已经被占用了")
		return
	}
	if err != nil {
		writeErr(w, 500, "注册失败")
		return
	}

	// 内测：新用户自动进默认小圈，并初始化提醒规则
	_, _ = s.Pool.Exec(ctx, `
		INSERT INTO conv_members (conv_id, user_id) VALUES ($1, $2)
		ON CONFLICT DO NOTHING`, db.DefaultConvID, uid)
	_, _ = s.Pool.Exec(ctx, `
		INSERT INTO notify_rules (user_id) VALUES ($1)
		ON CONFLICT DO NOTHING`, uid)

	a, ref, _ := s.issueTokens(uid)
	writeJSON(w, 201, map[string]any{
		"access_token": a, "refresh_token": ref,
		"user": s.userBrief(uid),
	})
}

// ── POST /api/auth/login ─────────────────────────────────
func (s *Server) handleLogin(w http.ResponseWriter, r *http.Request) {
	var in struct {
		Account  string `json:"account"`
		Password string `json:"password"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	ctx := r.Context()
	var uid, hash string
	err := s.Pool.QueryRow(ctx,
		`SELECT id::text, pass_hash FROM users WHERE starven_id=$1`,
		strings.ToUpper(strings.TrimSpace(in.Account))).Scan(&uid, &hash)
	if errors.Is(err, pgx.ErrNoRows) {
		rows, qerr := s.Pool.Query(ctx,
			`SELECT id::text, pass_hash FROM users WHERE nickname=$1 LIMIT 2`,
			strings.TrimSpace(in.Account))
		if qerr != nil {
			writeErr(w, 500, "查询失败")
			return
		}
		defer rows.Close()
		count := 0
		for rows.Next() {
			count++
			if count == 1 {
				_ = rows.Scan(&uid, &hash)
			}
		}
		if count == 0 {
			writeErr(w, 404, "没找到这个账号")
			return
		}
		if count > 1 {
			writeErr(w, 400, "同名伙伴较多，请用流星号登录")
			return
		}
	} else if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	if bcrypt.CompareHashAndPassword([]byte(hash), []byte(in.Password)) != nil {
		writeErr(w, 401, "密码不对")
		return
	}
	a, ref, _ := s.issueTokens(uid)
	writeJSON(w, 200, map[string]any{
		"access_token": a, "refresh_token": ref,
		"user": s.userBrief(uid),
	})
}

// ── POST /api/auth/refresh ───────────────────────────────
func (s *Server) handleRefresh(w http.ResponseWriter, r *http.Request) {
	var in struct {
		RefreshToken string `json:"refresh_token"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid, err := s.parseToken(in.RefreshToken, "refresh")
	if err != nil {
		writeErr(w, 401, err.Error())
		return
	}
	a, ref, _ := s.issueTokens(uid)
	writeJSON(w, 200, map[string]any{
		"access_token": a, "refresh_token": ref, "user": s.userBrief(uid),
	})
}

// ── GET/PATCH /api/me ────────────────────────────────────
func (s *Server) handleMe(w http.ResponseWriter, r *http.Request) {
	uid := userID(r)
	if r.Method == http.MethodPatch {
		var in struct {
			Nickname string `json:"nickname"`
		}
		if err := decodeJSON(r, &in); err != nil {
			writeErr(w, 400, "请求格式不对")
			return
		}
		in.Nickname = strings.TrimSpace(in.Nickname)
		if in.Nickname == "" {
			writeErr(w, 400, "昵称不能为空")
			return
		}
		_, err := s.Pool.Exec(r.Context(),
			`UPDATE users SET nickname=$1 WHERE id=$2`, in.Nickname, uid)
		if err != nil {
			writeErr(w, 500, "更新失败")
			return
		}
	}
	writeJSON(w, 200, s.userBrief(uid))
}

// ── GET/PATCH /api/me/notify ─────────────────────────────
func (s *Server) handleNotifyRule(w http.ResponseWriter, r *http.Request) {
	uid := userID(r)
	if r.Method == http.MethodPatch {
		var in struct {
			SameEnabled *bool `json:"same_enabled"`
			ReplyEnabled *bool `json:"reply_enabled"`
			SameCap     *int  `json:"same_cap"`
			ReplyCap    *int  `json:"reply_cap"`
		}
		if err := decodeJSON(r, &in); err != nil {
			writeErr(w, 400, "请求格式不对")
			return
		}
		_, _ = s.Pool.Exec(r.Context(), `
			INSERT INTO notify_rules (user_id) VALUES ($1) ON CONFLICT DO NOTHING`, uid)
		if in.SameEnabled != nil {
			_, _ = s.Pool.Exec(r.Context(), `UPDATE notify_rules SET same_enabled=$1 WHERE user_id=$2`, *in.SameEnabled, uid)
		}
		if in.ReplyEnabled != nil {
			_, _ = s.Pool.Exec(r.Context(), `UPDATE notify_rules SET reply_enabled=$1 WHERE user_id=$2`, *in.ReplyEnabled, uid)
		}
	}
	var same, reply bool
	var sc, rc int
	err := s.Pool.QueryRow(r.Context(), `
		SELECT same_enabled, reply_enabled, same_cap, reply_cap
		FROM notify_rules WHERE user_id=$1`, uid).Scan(&same, &reply, &sc, &rc)
	if err != nil {
		same, reply, sc, rc = true, true, 2, 5
	}
	writeJSON(w, 200, map[string]any{
		"same_enabled": same, "reply_enabled": reply,
		"same_cap": sc, "reply_cap": rc,
	})
}

// ── GET /api/users/search ────────────────────────────────
func (s *Server) handleUserSearch(w http.ResponseWriter, r *http.Request) {
	q := strings.TrimSpace(r.URL.Query().Get("q"))
	if q == "" {
		writeJSON(w, 200, []any{})
		return
	}
	rows, err := s.Pool.Query(r.Context(), `
		SELECT id::text, starven_id, nickname FROM users
		WHERE starven_id ILIKE $1 OR nickname ILIKE $1
		LIMIT 20`, "%"+q+"%")
	if err != nil {
		writeErr(w, 500, "搜索失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, sid, nick string
		_ = rows.Scan(&id, &sid, &nick)
		items = append(items, map[string]any{
			"id": id, "starven_id": sid, "nickname": nick,
		})
	}
	writeJSON(w, 200, items)
}

// ── GET /api/conversations ───────────────────────────────
// P2：带上 type / 最后一条消息 / 未读数，会话列表才像微信
func (s *Server) handleConversations(w http.ResponseWriter, r *http.Request) {
	uid := userID(r)
	rows, err := s.Pool.Query(r.Context(), `
		SELECT c.id::text, c.title, c.last_seq, c.is_group,
		       COALESCE((SELECT count(*) FROM conv_members x WHERE x.conv_id=c.id), 0),
		       COALESCE((SELECT count(*) FROM message_reads rd
		                 WHERE rd.conv_id=c.id AND rd.user_id=$1), 0),
		       COALESCE((SELECT m.payload->>'content' FROM messages m
		                 WHERE m.conv_id=c.id AND m.recalled=false
		                 ORDER BY m.seq DESC LIMIT 1), ''),
		       COALESCE((SELECT m.type FROM messages m
		                 WHERE m.conv_id=c.id AND m.recalled=false
		                 ORDER BY m.seq DESC LIMIT 1), 'text')
		FROM conversations c
		JOIN conv_members m ON m.conv_id = c.id
		WHERE m.user_id = $1
		ORDER BY c.last_seq DESC, c.created_at`, uid)
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var id, title, preview, mtype string
		var seq, memberCount, readCount int64
		var isGroup bool
		_ = rows.Scan(&id, &title, &seq, &isGroup, &memberCount,
			&readCount, &preview, &mtype)
		unread := seq - readCount
		if unread < 0 {
			unread = 0
		}
		items = append(items, map[string]any{
			"id": id, "title": title, "last_seq": seq,
			"type": map[bool]string{true: "group", false: "direct"}[isGroup],
			"member_count": memberCount, "unread": unread,
			"preview": preview, "last_type": mtype,
		})
	}
	writeJSON(w, 200, items)
}

// ── GET /api/conversations/{id}/messages ─────────────────
// P2：把完整 payload 交还客户端，图片/语音/文件/撤回/引用才能渲染
func (s *Server) handleHistory(w http.ResponseWriter, r *http.Request) {
	convID := chi.URLParam(r, "id")
	var n int
	err := s.Pool.QueryRow(r.Context(), `
		SELECT count(*) FROM conv_members WHERE conv_id=$1 AND user_id=$2`,
		convID, userID(r)).Scan(&n)
	if err != nil || n == 0 {
		writeErr(w, 403, "不在这个会话里")
		return
	}
	rows, err := s.Pool.Query(r.Context(), `
		SELECT m.seq, m.sender::text, u.nickname, COALESCE(u.avatar, ''),
		       m.type, m.payload::text,
		       m.recalled, COALESCE(m.reply_to, 0), COALESCE(m.file_id, ''), m.created_at
		FROM messages m JOIN users u ON u.id = m.sender
		WHERE m.conv_id=$1 ORDER BY m.seq DESC LIMIT 100`, convID)
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	defer rows.Close()
	items := []map[string]any{}
	for rows.Next() {
		var seq, replyTo int64
		var sender, nick, avatarFile, mtype, payload, fileID string
		var recalled bool
		var ts time.Time
		_ = rows.Scan(&seq, &sender, &nick, &avatarFile, &mtype, &payload,
			&recalled, &replyTo, &fileID, &ts)
		var p map[string]any
		if json.Unmarshal([]byte(payload), &p) != nil {
			p = map[string]any{}
		}
		var avatar string
		if avatarFile != "" {
			avatar = s.userAvatarURL(r.Context(), sender)
		}
		items = append([]map[string]any{{
			"t": "msg", "conv_id": convID, "seq": seq,
			"sender": sender, "sender_name": nick, "sender_avatar": avatar,
			"type": mtype, "payload": p,
			"content": p["content"],
			"recalled": recalled, "reply_to": replyTo, "file_id": fileID,
			"created_at": ts.Format(time.RFC3339),
		}}, items...)
	}
	writeJSON(w, 200, items)
}

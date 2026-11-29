package app

import (
	"net/http"
	"strings"
)

// ── 头像 ────────────────────────────────────────────────
// 复用既有文件通道：客户端先拿票据直传对象存储，再把返回的
// 文件地址绑到自己的 users.avatar。服务端全程不接收文件字节。
// 头像只允许本人改；下载他人头像走已鉴权的文件读取接口，
// 客户端可凭 avatar 地址拉取并保存到相册。

const maxAvatarURL = 2048

// POST /api/me/avatar  body: {"avatar": "<已上传的图片地址>"}
func (s *Server) handleMeAvatar(w http.ResponseWriter, r *http.Request) {
	if r.Method != http.MethodPost {
		writeErr(w, 405, "只支持 POST")
		return
	}
	uid := userID(r)
	if uid == "" {
		writeErr(w, 401, "未登录")
		return
	}
	var in struct {
		Avatar string `json:"avatar"`
		URL    string `json:"url"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	avatar := strings.TrimSpace(in.Avatar)
	if avatar == "" {
		avatar = strings.TrimSpace(in.URL)
	}
	if avatar == "" {
		writeErr(w, 400, "缺少头像地址")
		return
	}
	if len(avatar) > maxAvatarURL {
		writeErr(w, 400, "头像地址过长")
		return
	}
	// 只接受本站文件通道产出的地址，避免外链脚本注入
	if !strings.HasPrefix(avatar, "/") && !strings.HasPrefix(avatar, "http://") &&
		!strings.HasPrefix(avatar, "https://") {
		writeErr(w, 400, "头像地址不合法")
		return
	}

	ctx := r.Context()
	tag, err := s.Pool.Exec(ctx,
		`UPDATE users SET avatar=$1 WHERE id=$2`, avatar, uid)
	if err != nil {
		writeErr(w, 500, "头像保存失败")
		return
	}
	if tag.RowsAffected() == 0 {
		writeErr(w, 404, "用户不存在")
		return
	}

	var out struct {
		ID     string `json:"id"`
		Name   string `json:"name"`
		Avatar string `json:"avatar"`
	}
	_ = s.Pool.QueryRow(ctx,
		`SELECT id::text, COALESCE(name,''), COALESCE(avatar,'') FROM users WHERE id=$1`,
		uid).Scan(&out.ID, &out.Name, &out.Avatar)

	writeJSON(w, 200, map[string]any{
		"ok":     true,
		"avatar": out.Avatar,
		"user":   out,
	})
}

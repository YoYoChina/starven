package app

import (
	"context"
	"errors"
	"net/http"
	"time"

	"github.com/jackc/pgx/v5"
)

// ── 自定义头像 ────────────────────────────────────────────
// 复用文件直传通道：客户端先把图片走 /files/ticket + /files/complete
// 传到对象存储拿到 file_id（conv_id 留空），再 POST /me/avatar {file_id}
// 把 file_id 写进 users.avatar。展示时用 userAvatarURL 换 30 分钟只读直链。
// users.avatar 为空表示用户仍用 emoji 形象，不发头像图。

// userAvatarURL 返回某用户的头像只读直链；没有自定义头像时返回空串。
func (s *Server) userAvatarURL(ctx context.Context, userID string) string {
	if s.Minio == nil || userID == "" {
		return ""
	}
	var fileID string
	if err := s.Pool.QueryRow(ctx, `SELECT COALESCE(avatar, '') FROM users WHERE id=$1`, userID).
		Scan(&fileID); err != nil || fileID == "" {
		return ""
	}
	var key string
	if err := s.Pool.QueryRow(ctx, `SELECT object_key FROM file_meta WHERE file_id=$1`, fileID).
		Scan(&key); err != nil || key == "" {
		return ""
	}
	u, err := s.Minio.PresignedGetObject(ctx, s.Cfg.MinioBucket, key, 30*time.Minute, nil)
	if err != nil {
		return ""
	}
	return u.String()
}

// GET/POST /api/me/avatar
// GET  -> {avatar_url, avatar_file}
// POST -> {file_id} 设为头像；{file_id:""} 清空回到 emoji
func (s *Server) handleMeAvatar(w http.ResponseWriter, r *http.Request) {
	uid, ctx := userID(r), r.Context()

	if r.Method == http.MethodPost {
		var in struct {
			FileID string `json:"file_id"`
		}
		if err := decodeJSON(r, &in); err != nil {
			writeErr(w, 400, "请求格式不对")
			return
		}
		if in.FileID != "" {
			var owner string
			err := s.Pool.QueryRow(ctx, `SELECT owner::text FROM file_meta WHERE file_id=$1`,
				in.FileID).Scan(&owner)
			if errors.Is(err, pgx.ErrNoRows) {
				writeErr(w, 404, "图片不存在，请先上传")
				return
			}
			if err != nil {
				writeErr(w, 500, "校验失败")
				return
			}
			if owner != uid {
				writeErr(w, 403, "只能用自己的图片做头像")
				return
			}
		}
		if _, err := s.Pool.Exec(ctx, `UPDATE users SET avatar=$1 WHERE id=$2`, in.FileID, uid); err != nil {
			writeErr(w, 500, "头像保存失败")
			return
		}
		writeJSON(w, 200, map[string]any{
			"avatar_file": in.FileID,
			"avatar_url":  s.userAvatarURL(ctx, uid),
		})
		return
	}

	var fileID string
	_ = s.Pool.QueryRow(ctx, `SELECT COALESCE(avatar,'') FROM users WHERE id=$1`, uid).Scan(&fileID)
	writeJSON(w, 200, map[string]any{
		"avatar_file": fileID,
		"avatar_url":  s.userAvatarURL(ctx, uid),
	})
}

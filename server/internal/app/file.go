package app

import (
	"errors"
	"fmt"
	"net/http"
	"path/filepath"
	"strings"
	"time"

	"github.com/go-chi/chi/v5"
	"github.com/jackc/pgx/v5"
)

// ── 硬约束 ─────────────────────────────────────────────
// 本服务全程不接收、不缓冲、不落盘任何文件字节。
// 只做：鉴权 → 校验配额 → 签发预签名票据 → 存一行元数据。
// 文件由客户端直传对象存储；超大文件可走 WebRTC DataChannel P2P。
// 验收：服务进程内存上限 256MB 传 2GB，内存曲线应当平坦。

const quotaKey = "cfg:max_single_file_mb"

func (s *Server) currentQuotaMB(r *http.Request) int64 {
	mb := s.Cfg.MaxSingleFileMB
	if s.Redis != nil {
		if v, err := s.Redis.Get(r.Context(), quotaKey).Int64(); err == nil && v > 0 {
			mb = v
			_ = s.Redis.Expire(r.Context(), quotaKey, 60*time.Second).Err()
		}
	}
	return mb
}

// GET /api/files/quota —— 管理员改配额：redis-cli SET cfg:max_single_file_mb 100
func (s *Server) handleQuota(w http.ResponseWriter, r *http.Request) {
	writeJSON(w, 200, map[string]any{
		"max_single_file_mb": s.currentQuotaMB(r),
		"note":               "超限请走 LFS / 分卷；票据 15 分钟有效",
	})
}

// POST /api/files/ticket
func (s *Server) handleTicket(w http.ResponseWriter, r *http.Request) {
	var in struct {
		SHA256  string `json:"sha256"`
		Size    int64  `json:"size"`
		Mime    string `json:"mime"`
		ConvID  string `json:"conv_id"`
		FileID  string `json:"file_id"`
		Name    string `json:"filename"`
	}
	if err := decodeJSON(r, &in); err != nil {
		writeErr(w, 400, "请求格式不对")
		return
	}
	uid := userID(r)
	ctx := r.Context()

	limit := s.currentQuotaMB(r) * 1024 * 1024
	if in.Size > limit {
		writeJSON(w, 413, map[string]any{
			"error":    fmt.Sprintf("单文件上限 %d MB，请走 LFS 或分卷", limit/1024/1024),
			"limit_mb": limit / 1024 / 1024,
			"need_lfs": true,
		})
		return
	}

	// 秒传：哈希 + 大小命中，零字节上传
	if in.SHA256 != "" && in.Size > 0 {
		var fid string
		err := s.Pool.QueryRow(ctx, `
			SELECT file_id::text FROM file_meta
			WHERE sha256=$1 AND size_bytes=$2 LIMIT 1`,
			in.SHA256, in.Size).Scan(&fid)
		if err == nil {
			writeJSON(w, 200, map[string]any{
				"instant": true, "file_id": fid,
				"note": "已存在相同文件，直接复用，无需上传",
			})
			return
		}
	}

	if s.Minio == nil {
		writeErr(w, 503, "对象存储未就绪，请检查 MINIO_* 配置")
		return
	}

	fid := in.FileID
	if fid == "" {
		if err := s.Pool.QueryRow(ctx, `SELECT gen_random_uuid()::text`).Scan(&fid); err != nil {
			writeErr(w, 500, "生成文件编号失败")
			return
		}
	}
	name := filepath.Base(strings.ReplaceAll(in.Name, "\\", "/"))
	if name == "." || name == "/" || name == "" {
		name = "file.bin"
	}
	objectKey := fmt.Sprintf("f/%s/%s", fid, name)

	u, err := s.Minio.PresignedPutObject(ctx, s.Cfg.MinioBucket,
		objectKey, 15*time.Minute)
	if err != nil {
		writeErr(w, 500, "签发上传票据失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"instant":    false,
		"file_id":    fid,
		"method":     "PUT",
		"upload_url": u.String(),
		"object_key": objectKey,
		"expires_in": 900,
		"note":       "客户端用 PUT 直传该地址，不要经过本服务",
	})
}

// POST /api/files/complete —— 客户端直传完成后回调，只写元数据
func (s *Server) handleComplete(w http.ResponseWriter, r *http.Request) {
	var in struct {
		FileID    string `json:"file_id"`
		ObjectKey string `json:"object_key"`
		SHA256    string `json:"sha256"`
		Size      int64  `json:"size"`
		Mime      string `json:"mime"`
		ConvID    string `json:"conv_id"`
	}
	if err := decodeJSON(r, &in); err != nil || in.FileID == "" || in.ObjectKey == "" {
		writeErr(w, 400, "请求格式不对")
		return
	}
	_, err := s.Pool.Exec(r.Context(), `
		INSERT INTO file_meta
		    (file_id, sha256, size_bytes, mime, owner, conv_id, object_key)
		VALUES ($1,$2,$3,$4,$5,NULLIF($6,'')::uuid,$7)
		ON CONFLICT (file_id) DO NOTHING`,
		in.FileID, in.SHA256, in.Size, in.Mime, userID(r), in.ConvID, in.ObjectKey)
	if err != nil {
		writeErr(w, 500, "元数据保存失败")
		return
	}
	writeJSON(w, 200, map[string]any{"ok": true, "file_id": in.FileID})
}

// GET /api/files/{id} —— 下发只读直链，同样不代理字节
func (s *Server) handleFileGet(w http.ResponseWriter, r *http.Request) {
	fid := chi.URLParam(r, "id")
	ctx := r.Context()
	var key, owner, conv string
	err := s.Pool.QueryRow(ctx, `
		SELECT object_key, owner::text, COALESCE(conv_id::text, '')
		FROM file_meta WHERE file_id=$1`, fid).
		Scan(&key, &owner, &conv)
	if errors.Is(err, pgx.ErrNoRows) {
		writeErr(w, 404, "文件不存在")
		return
	}
	if err != nil {
		writeErr(w, 500, "查询失败")
		return
	}
	if owner != userID(r) && conv != "" {
		var n int
		_ = s.Pool.QueryRow(ctx, `
			SELECT count(*) FROM conv_members WHERE conv_id=$1 AND user_id=$2`,
			conv, userID(r)).Scan(&n)
		if n == 0 {
			writeErr(w, 403, "无权访问")
			return
		}
	}
	if s.Minio == nil {
		writeErr(w, 503, "对象存储未就绪")
		return
	}
	u, err := s.Minio.PresignedGetObject(ctx, s.Cfg.MinioBucket,
		key, 30*time.Minute, nil)
	if err != nil {
		writeErr(w, 500, "签发下载链接失败")
		return
	}
	writeJSON(w, 200, map[string]any{
		"file_id": fid, "download_url": u.String(), "expires_in": 1800,
	})
}

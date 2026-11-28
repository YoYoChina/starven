package app

import (
	"context"
	"time"

	"github.com/jackc/pgx/v5/pgxpool"
	"github.com/minio/minio-go/v7"
	"github.com/redis/go-redis/v9"
	"starven/server/internal/config"
)

var cst = time.FixedZone("CST", 8*3600)

type Server struct {
	Cfg     config.Config
	Pool    *pgxpool.Pool
	Redis   *redis.Client
	Minio   *minio.Client
	Hub     *Hub
	Started time.Time
}

func (s *Server) Today() string {
	return time.Now().In(cst).Format("2006-01-02")
}

func (s *Server) Close(ctx context.Context) {
	if s.Pool != nil {
		s.Pool.Close()
	}
	if s.Redis != nil {
		_ = s.Redis.Close()
	}
}

// Placeholder 明确标记 P1/P2 模块尚未实现，避免误以为已经可用。
func Placeholder(name string) map[string]any {
	return map[string]any{
		"error":  name + " 将在后续版本开放（当前仓库为 P0 骨架）",
		"module": name,
		"status": 501,
	}
}

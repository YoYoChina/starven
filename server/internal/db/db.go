package db

import (
	"context"
	"embed"
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed schema.sql
var schemaFS embed.FS

const DefaultConvID = "11111111-1111-1111-1111-111111111111"

func Open(ctx context.Context, dsn string) (*pgxpool.Pool, error) {
	pool, err := pgxpool.New(ctx, dsn)
	if err != nil {
		return nil, fmt.Errorf("创建连接池: %w", err)
	}
	if err := pool.Ping(ctx); err != nil {
		pool.Close()
		return nil, fmt.Errorf("连接 PostgreSQL 失败: %w", err)
	}
	return pool, nil
}

func Migrate(ctx context.Context, pool *pgxpool.Pool) error {
	b, err := schemaFS.ReadFile("schema.sql")
	if err != nil {
		return err
	}
	// pgx 默认走扩展协议，一条 prepare 不能塞多条语句；按分号拆成单条执行。
	for _, raw := range strings.Split(string(b), ";") {
		var kept []string
		for _, line := range strings.Split(raw, "\n") {
			if strings.HasPrefix(strings.TrimSpace(line), "--") {
				continue
			}
			kept = append(kept, line)
		}
		q := strings.TrimSpace(strings.Join(kept, "\n"))
		if q == "" {
			continue
		}
		if _, err := pool.Exec(ctx, q); err != nil {
			head := q
			if len(head) > 80 {
				head = head[:80]
			}
			return fmt.Errorf("执行建表: %w (语句: %s)", err, head)
		}
	}
	return nil
}

// Seed 建立内测默认小圈会话，保证第一个注册的用户进去就能说话。
func Seed(ctx context.Context, pool *pgxpool.Pool) error {
	_, err := pool.Exec(ctx, `
		INSERT INTO conversations (id, type, title)
		VALUES ($1, 'group', '星湾小圈')
		ON CONFLICT (id) DO NOTHING
	`, DefaultConvID)
	return err
}

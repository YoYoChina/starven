package db

import (
	"context"
	"embed"
	"fmt"
	"strings"

	"github.com/jackc/pgx/v5/pgxpool"
)

//go:embed schema.sql
//go:embed seed_content.sql
var schemaFS embed.FS

const DefaultConvID = "11111111-1111-1111-1111-111111111111"

// 官方种子账号：只用来署名内容池，密码字段填不可能命中的占位值，无法登录。
const OfficialUserID = "00000000-0000-0000-0000-000000000001"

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

// Seed 建立默认会话与官方账号。品牌从「星湾小圈」改为「流星圈」时，
// 老库里已存在的那条会话也顺手改名，不影响 conv_id 和历史消息。
func Seed(ctx context.Context, pool *pgxpool.Pool) error {
	if _, err := pool.Exec(ctx, `
		INSERT INTO users (id, starven_id, nickname, pass_hash)
		VALUES ($1, 'SV-EDITOR', '流星编辑部', '!')
		ON CONFLICT (id) DO NOTHING`, OfficialUserID); err != nil {
		return fmt.Errorf("创建官方账号: %w", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO conversations (id, type, title)
		VALUES ($1, 'group', '流星圈')
		ON CONFLICT (id) DO NOTHING`, DefaultConvID); err != nil {
		return fmt.Errorf("创建默认会话: %w", err)
	}
	if _, err := pool.Exec(ctx, `
		UPDATE conversations SET title = '流星圈'
		WHERE id = $1 AND title IN ('星湾小圈', '星光小圈')`, DefaultConvID); err != nil {
		return fmt.Errorf("默认会话改名: %w", err)
	}
	if _, err := pool.Exec(ctx, `
		INSERT INTO official_topics (id, title, subtitle)
		VALUES (1, '本周主线 · 你最近在为谁留一盏灯？', '写一句就够，同频的人会看见')
		ON CONFLICT (id) DO NOTHING`); err != nil {
		return fmt.Errorf("创建运营话题: %w", err)
	}
	// 下期话题候选，供轻度共创投票；重复启动不覆盖已有票数
	if _, err := pool.Exec(ctx, `
		INSERT INTO topic_options (id, title) VALUES
		  ('t1', '深夜里最舍不得删的一条消息'),
		  ('t2', '你和某个人是怎么自然聊起来的'),
		  ('t3', '今年最想和搭子一起做的一件小事'),
		  ('t4', '有没有一个地方，你一去就松下来')
		ON CONFLICT (id) DO NOTHING`); err != nil {
		return fmt.Errorf("创建话题候选: %w", err)
	}
	return nil
}

// SeedContent 灌官方种子内容池（120 条）。整段一次执行，
// 每条带 seed_key，重复启动不会重复灌；失败只记日志，不阻断服务启动。
func SeedContent(ctx context.Context, pool *pgxpool.Pool) error {
	b, err := schemaFS.ReadFile("seed_content.sql")
	if err != nil {
		return err
	}
	// 与 Migrate 同理：按分号拆成单条执行，兼容 pgx 的扩展协议。
	// 种子文案里用的是中文标点，不会误拆。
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
			return fmt.Errorf("灌入种子内容: %w", err)
		}
	}
	return nil
}

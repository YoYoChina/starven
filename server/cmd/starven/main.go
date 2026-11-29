package main

import (
	"context"
	"log"
	"net/http"
	"os"
	"os/signal"
	"syscall"
	"time"

	"github.com/minio/minio-go/v7"
	"github.com/minio/minio-go/v7/pkg/credentials"
	"github.com/redis/go-redis/v9"
	"starven/server/internal/app"
	"starven/server/internal/config"
	"starven/server/internal/db"
)

func main() {
	cfg := config.Load()
	if cfg.JWTSecret == "CHANGE_ME_IN_PRODUCTION" {
		log.Println("⚠ 警告：JWT_SECRET 还是默认值，上线前务必改掉")
	}

	ctx := context.Background()
	pool, err := db.Open(ctx, cfg.DatabaseURL)
	if err != nil {
		log.Fatal(err)
	}
	if err := db.Migrate(ctx, pool); err != nil {
		log.Fatal(err)
	}
	if err := db.Seed(ctx, pool); err != nil {
		log.Fatal(err)
	}
	if err := db.SeedContent(ctx, pool); err != nil {
		log.Printf("⚠ 种子内容灌入失败（不影响服务）: %v", err)
	} else {
		log.Println("✓ 官方种子内容已就绪")
	}
	log.Println("✓ PostgreSQL 已连接并完成建表")

	rdb := redis.NewClient(&redis.Options{
		Addr:     cfg.RedisAddr,
		Password: cfg.RedisPass,
	})
	if err := rdb.Ping(ctx).Err(); err != nil {
		log.Printf("⚠ Redis 未就绪（频控会退化为数据库计数）: %v", err)
		rdb = nil
	} else {
		log.Println("✓ Redis 已连接")
	}

	var mc *minio.Client
	if cfg.MinioEndpoint != "" {
		mc, err = minio.New(cfg.MinioEndpoint, &minio.Options{
			Creds:  credentials.NewStaticV4(cfg.MinioAccess, cfg.MinioSecret, ""),
			Secure: cfg.MinioSSL,
		})
		if err != nil {
			log.Printf("⚠ 对象存储初始化失败，文件直传接口将返回 503: %v", err)
			mc = nil
		} else {
			if err := ensureBucket(ctx, mc, cfg.MinioBucket); err != nil {
				log.Printf("⚠ 桶检查失败: %v", err)
				mc = nil
			} else {
				log.Println("✓ 对象存储已连接")
			}
		}
	}

	s := &app.Server{
		Cfg:     cfg,
		Pool:    pool,
		Redis:   rdb,
		Minio:   mc,
		Hub:     app.NewHub(),
		Started: time.Now(),
	}

	srv := &http.Server{
		Addr:              ":" + cfg.Port,
		Handler:           s.Routes(),
		ReadHeaderTimeout: 10 * time.Second,
		IdleTimeout:       120 * time.Second,
	}

	go func() {
		log.Printf("流星后端已启动 :%s  (官网 Halo 由 Nginx 继续托管)", cfg.Port)
		if err := srv.ListenAndServe(); err != nil && err != http.ErrServerClosed {
			log.Fatal(err)
		}
	}()

	quit := make(chan os.Signal, 1)
	signal.Notify(quit, syscall.SIGINT, syscall.SIGTERM)
	<-quit
	log.Println("正在关闭…")
	shutdownCtx, cancel := context.WithTimeout(context.Background(), 8*time.Second)
	defer cancel()
	_ = srv.Shutdown(shutdownCtx)
	s.Close(shutdownCtx)
}

func ensureBucket(ctx context.Context, mc *minio.Client, bucket string) error {
	exists, err := mc.BucketExists(ctx, bucket)
	if err != nil {
		return err
	}
	if !exists {
		return mc.MakeBucket(ctx, bucket, minio.MakeBucketOptions{})
	}
	return nil
}

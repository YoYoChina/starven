package config

import (
	"os"
	"strconv"
)

type Config struct {
	Port        string
	DatabaseURL string
	RedisAddr   string
	RedisPass   string
	JWTSecret   string
	AllowOrigin string

	MinioEndpoint string
	MinioAccess   string
	MinioSecret   string
	MinioBucket   string
	MinioSSL      bool

	MaxSingleFileMB int64
}

func env(k, def string) string {
	if v := os.Getenv(k); v != "" {
		return v
	}
	return def
}

func Load() Config {
	mb, _ := strconv.ParseInt(env("MAX_SINGLE_FILE_MB", "25"), 10, 64)
	if mb <= 0 {
		mb = 25
	}
	return Config{
		Port:        env("PORT", "8080"),
		DatabaseURL: env("DATABASE_URL", "postgres://starven:starven@127.0.0.1:5432/starven?sslmode=disable"),
		RedisAddr:   env("REDIS_ADDR", "127.0.0.1:6379"),
		RedisPass:   env("REDIS_PASS", ""),
		JWTSecret:   env("JWT_SECRET", "CHANGE_ME_IN_PRODUCTION"),
		AllowOrigin: env("ALLOW_ORIGIN", "*"),

		MinioEndpoint: env("MINIO_ENDPOINT", "127.0.0.1:9000"),
		MinioAccess:   env("MINIO_ACCESS", "starven"),
		MinioSecret:   env("MINIO_SECRET", "starven_secret"),
		MinioBucket:   env("MINIO_BUCKET", "starven-files"),
		MinioSSL:      env("MINIO_SSL", "false") == "true",

		MaxSingleFileMB: mb,
	}
}

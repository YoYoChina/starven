#!/usr/bin/env bash
# 星湾 App 服务端一键部署（全程命令，不开编辑器、不手贴 nginx）
# 用法： bash server/deploy.sh
set -euo pipefail

REPO="$(cd "$(dirname "$0")/.." && pwd)"
cd "$REPO/server"

echo "==> [0/4] 环境检查"
[ "$(id -u)" -eq 0 ] || { echo "请用 root 运行：先执行 sudo -i"; exit 1; }
command -v docker >/dev/null || { echo "缺 Docker：curl -fsSL https://get.docker.com | bash"; exit 1; }
if docker compose version >/dev/null 2>&1; then DC="docker compose"
elif command -v docker-compose >/dev/null 2>&1; then DC="docker-compose"
else echo "缺 docker compose 插件"; exit 1; fi
echo "    compose = $DC"

echo "==> [1/4] 生成 .env（JWT 随机，不用 nano）"
if [ ! -f .env ]; then
  cp .env.example .env
  S="$(openssl rand -hex 32 2>/dev/null || head -c 32 /dev/urandom | od -An -tx1 | tr -d ' \n')"
  sed -i "s|^JWT_SECRET=.*|JWT_SECRET=$S|" .env
  echo "    ok  .env 已生成"
else
  echo "    ok  .env 已存在，保留原值"
fi

echo "==> [2/4] 启动容器并等健康检查"
$DC up -d --build
for _ in $(seq 1 40); do
  curl -fsS http://127.0.0.1:8080/api/health >/dev/null 2>&1 && break
  sleep 2
done
if ! curl -fsS http://127.0.0.1:8080/api/health; then
  echo "    !! API 未起来，看日志： $DC logs -f api"; exit 1
fi
echo "    ok  本机 8080 通"

echo "==> [3/4] 自动注入 nginx 反代（幂等 + 备份 + 失败回滚）"
INC="$(mktemp)"
trap 'rm -f "$INC"' EXIT
grep -vE '^[[:space:]]*(#|$)' "$REPO/server/nginx/starven-locations.conf" > "$INC"

CONF="$(grep -rlE 'server_name[^;]*m\.starven\.cn' \
  /etc/nginx /usr/local/nginx/conf /www/server/panel/vhost/nginx 2>/dev/null | head -1 || true)"
if [ -z "$CONF" ]; then
  echo "    !! 没找到含 m.starven.cn 的 nginx 配置"
  echo "       手动把下面文件内容贴进 server{} 的 location / 之前："
  echo "       $REPO/server/nginx/starven-locations.conf"
  exit 1
fi
echo "    配置文件 = $CONF"

if grep -q 'location /api/' "$CONF"; then
  echo "    ok  已注入过，跳过"
else
  BAK="$CONF.bak.starven.$(date +%s)"
  cp -a "$CONF" "$BAK"

  # 优先插在第一个 location / { 之前
  awk -v inc="$INC" '
    BEGIN { while ((getline l < inc) > 0) b = b l "\n"; close(inc) }
    !d && /^[[:space:]]*location[[:space:]]+\/[[:space:]]*\{/ { printf "%s", b; d=1 }
    { print }
  ' "$CONF" > "$CONF.tmp"

  # 兜底：没有显式 location / 时，插在 server_name 行之后
  if ! grep -q 'location /api/' "$CONF.tmp"; then
    awk -v inc="$INC" '
      BEGIN { while ((getline l < inc) > 0) b = b l "\n"; close(inc) }
      { print }
      !d && /server_name/ && /m\.starven\.cn/ { printf "%s", b; d=1 }
    ' "$CONF" > "$CONF.tmp"
  fi
  mv "$CONF.tmp" "$CONF"

  if command -v nginx >/dev/null 2>&1; then
    if nginx -t >/dev/null 2>&1; then
      nginx -s reload 2>/dev/null || systemctl reload nginx 2>/dev/null || true
      echo "    ok  已注入并 reload（备份 $BAK）"
    else
      cp -a "$BAK" "$CONF"
      echo "    !! nginx -t 未通过，已原样回滚，线上未受影响"; nginx -t; exit 1
    fi
  else
    echo "    !! 宿主无 nginx 命令（多半跑在容器里）"
    echo "       配置已写入 $CONF，请进 nginx 容器执行 nginx -s reload"
    echo "       并把片段中的 127.0.0.1:8080 改为宿主机网关，如 172.17.0.1:8080"
  fi
fi

echo "==> [4/4] 外域验证"
sleep 2
if curl -fsS --max-time 10 https://m.starven.cn/api/health; then
  echo "    ok  全链路通，App 现在可以注册登录了"
else
  echo "    !! 本机通、外域不通 → 检查 nginx 是否在容器内 / 安全组 / HTTPS 终止层"
  echo "       curl -v https://m.starven.cn/api/health"
  echo "       $DC logs --tail=50 api"
fi

echo
echo "常用： $DC ps | $DC logs -f api | $DC restart api"
echo "热改单文件上限： $DC exec redis redis-cli SET cfg:max_single_file_mb 100"

#!/usr/bin/env bash
# 星湾 App 服务端一键部署（全程命令，不开编辑器、不手贴 nginx）
# 用法： bash server/deploy.sh
# 可指定配置： STARVEN_NGINX_CONF=/确切路径 bash server/deploy.sh
#
# nginx 定位原则（找不到就停，绝不瞎写）：
#   ① nginx -T 全量 dump  → ② 常见目录 grep → ③ 受限全盘 find（限时 20s）
#   ④ 多个命中不瞎选，打印出来停；唯一命中才继续
#   ⑤ 只在「含 ssl_certificate / listen 443 且 server_name 含 m.starven.cn」的
#      server 块内插入，绝不碰 80 跳转块，绝不改动 ssl 证书行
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

# ══════════════════════════════════════════════════════════════
echo "==> [3/4] 定位 m.starven.cn 的 nginx 配置（只读搜索，找不到就停）"
INC="$(mktemp)"
trap 'rm -f "$INC"' EXIT
grep -vE '^[[:space:]]*(#|$)' "$REPO/server/nginx/starven-locations.conf" > "$INC"

CONF=""
HITS=""

if [ -n "${STARVEN_NGINX_CONF:-}" ]; then
  CONF="$STARVEN_NGINX_CONF"
  echo "    使用指定路径: $CONF"
fi

# ① nginx -T：dump 真实加载的全部配置（含 include），最准
if [ -z "$CONF" ] && command -v nginx >/dev/null 2>&1; then
  DUMP="$(nginx -T 2>/dev/null || true)"
  HITS="$(printf '%s\n' "$DUMP" | awk '
    /^# configuration file / {
      f=$0; sub(/^# configuration file /,"",f); sub(/:$/,"",f); next
    }
    /^[[:space:]]*server_name/ && /m\.starven\.cn/ && f!="" { print f }
  ' | sort -u)"
  [ -n "$HITS" ] && echo "    nginx -T 命中:"
  [ -n "$HITS" ] && printf '       %s\n' $HITS
fi

# ② 常见目录（含宝塔 / 阿里云常见挂载点）
if [ -z "$CONF" ] && [ -z "$HITS" ]; then
  HITS="$(grep -rlE '^[[:space:]]*server_name[^;]*m\.starven\.cn' \
    /etc/nginx /usr/local/nginx/conf /www/server/panel/vhost/nginx \
    /www/server/nginx/conf /etc/nginx/conf.d /opt /home/wwwroot \
    2>/dev/null | sort -u || true)"
  [ -n "$HITS" ] && echo "    目录 grep 命中:"
  [ -n "$HITS" ] && printf '       %s\n' $HITS
fi

# ③ 受限全盘搜索（排除 /proc /sys /dev /run /var/lib/docker，限时 20s）
if [ -z "$CONF" ] && [ -z "$HITS" ]; then
  echo "    常规路径没找到，全盘搜一次（限时 20s，不写任何文件）…"
  HITS="$(timeout 20 find / \( -path /proc -o -path /sys -o -path /dev \
      -o -path /run -o -path /var/lib/docker \) -prune -o \
      -type f \( -name '*.conf' -o -name '*.vhost' \) -print 2>/dev/null \
    | xargs -r grep -lE '^[[:space:]]*server_name[^;]*m\.starven\.cn' \
      2>/dev/null | sort -u || true)"
  [ -n "$HITS" ] && echo "    全盘命中:"
  [ -n "$HITS" ] && printf '       %s\n' $HITS
fi

# ④ 唯一性判断：多个不瞎选
if [ -z "$CONF" ]; then
  N="$(printf '%s\n' "$HITS" | sed '/^$/d' | wc -l)"
  if [ "$N" -eq 1 ]; then
    CONF="$(printf '%s\n' "$HITS" | sed '/^$/d')"
  elif [ "$N" -gt 1 ]; then
    echo "    !! 找到 $N 个含 m.starven.cn 的配置，不瞎选，停在这里："
    printf '       %s\n' $HITS
    echo "       确认哪个是 443 server 块后重跑："
    echo "       STARVEN_NGINX_CONF=/确切路径 bash $0"
    exit 1
  fi
fi

if [ -z "$CONF" ] || [ ! -f "$CONF" ]; then
  echo "    !! 全盘也没找到 → 没改任何文件、没 reload，官网完全没动"
  echo "       把 $REPO/server/nginx/starven-locations.conf 的 2 个 location"
  echo "       手动贴进 443 server{} 的 location / 之前，再 nginx -t && nginx -s reload"
  exit 1
fi

echo "    目标配置 = $CONF"
echo "    ssl_certificate 行数 = $(grep -c 'ssl_certificate' "$CONF" || true)（原样不动）"

if grep -q 'location /api/' "$CONF"; then
  echo "    ok  已注入过，跳过写入"
else
  # 只在「443 / 含 ssl_certificate + server_name m.starven.cn」的 server 块内
  # 找第一个 location 行号；找不到就停，绝不插进 80 跳转块。
  LN="$(awk '
    /^[[:space:]]*server[[:space:]]*\{/ { ins=1; d=0; ssl=0; nm=0; found=0 }
    ins {
      o=gsub(/\{/,"{"); c=gsub(/\}/,"}"); d+=o-c
      if ($0 ~ /ssl_certificate/ || $0 ~ /listen[^;]*443/) ssl=1
      if ($0 ~ /server_name/ && $0 ~ /m\.starven\.cn/) nm=1
      if (!found && ssl && nm && $0 ~ /^[[:space:]]*location[[:space:]]/) {
        print NR; found=1
      }
      if (d<=0) ins=0
    }
  ' "$CONF" | head -1 || true)"

  if [ -z "$LN" ]; then
    echo "    !! 没定位到「443 + ssl_certificate + m.starven.cn」块内的 location"
    echo "       不瞎写、不 reload。请把下面命令的输出贴给我判断："
    echo "       sudo nginx -T 2>/dev/null | grep -nE 'configuration file|server_name|listen 443|ssl_certificate|location /'"
    exit 1
  fi
  echo "    插入点 = 第 $LN 行之前（443 块内，80 跳转块不受影响）"

  BAK="$CONF.bak.starven.$(date +%s)"
  cp -a "$CONF" "$BAK"
  { head -n "$((LN-1))" "$CONF"; cat "$INC"; tail -n +"$LN" "$CONF"; } > "$CONF.tmp"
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
    echo "    !! 宿主无 nginx 命令（多半跑在容器里），已写配置但未 reload"
    NGX_CT="$(docker ps --format '{{.Names}}' 2>/dev/null | grep -i nginx | head -1 || true)"
    if [ -n "$NGX_CT" ]; then
      echo "       检测到 nginx 容器: $NGX_CT"
      echo "       docker exec $NGX_CT nginx -t && docker exec $NGX_CT nginx -s reload"
    fi
    echo "       若容器访问不到宿主 8080，把片段里 127.0.0.1:8080 改成网关 172.17.0.1:8080"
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

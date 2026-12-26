#!/usr/bin/env bash
# 放置于本地正式机 /opt/prod-apps/my-app/deploy.sh
# 作用：固定白名单部署脚本——记录当前版本 -> 拉取指定成品镜像 -> 更新容器 -> 校验健康状态 -> 失败自动回滚。

set -euo pipefail

APP_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
NEW_TAG="${1:?Usage: deploy.sh <image_tag>}"

# 仅允许合法的镜像 Tag 字符，防止参数注入
if [[ ! "$NEW_TAG" =~ ^[a-zA-Z0-9._-]+$ ]]; then
  echo "Invalid image tag: $NEW_TAG" >&2
  exit 1
fi

STATE_FILE="${APP_DIR}/.current_tag"
PREV_TAG="latest"
if [[ -f "$STATE_FILE" ]]; then
  PREV_TAG="$(cat "$STATE_FILE")"
fi

cd "$APP_DIR"

echo "[deploy] Deploying tag: ${NEW_TAG} (previous: ${PREV_TAG})"

# 1. 拉取目标成品镜像
IMAGE_TAG="$NEW_TAG" docker compose pull app

# 2. 更新容器（严禁使用 down -v，避免误删任何数据卷）
IMAGE_TAG="$NEW_TAG" docker compose up -d --no-deps app

# 3. 等待容器健康检查通过（最多 60 秒）
CONTAINER_ID="$(docker compose ps -q app)"
HEALTHY=0
for i in $(seq 1 30); do
  STATUS="$(docker inspect --format='{{if .State.Health}}{{.State.Health.Status}}{{else}}{{.State.Status}}{{end}}' "$CONTAINER_ID" 2>/dev/null || echo "unknown")"
  echo "[deploy] Health check (${i}/30): ${STATUS}"
  if [[ "$STATUS" == "healthy" || "$STATUS" == "running" ]]; then
    if [[ "$STATUS" == "healthy" ]]; then
      HEALTHY=1
      break
    fi
  fi
  if [[ "$STATUS" == "unhealthy" || "$STATUS" == "exited" ]]; then
    break
  fi
  sleep 2
done

if [[ "$HEALTHY" -eq 1 ]]; then
  echo "$NEW_TAG" > "$STATE_FILE"
  echo "[deploy] Success! Active tag is now: ${NEW_TAG}"
  exit 0
fi

# 4. 健康检查失败：自动回滚至上一版本
echo "[deploy] Health check FAILED! Rolling back to previous tag: ${PREV_TAG}" >&2
IMAGE_TAG="$PREV_TAG" docker compose up -d --no-deps app
exit 1

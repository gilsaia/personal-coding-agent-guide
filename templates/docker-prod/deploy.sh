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
PREV_TAG=""
if [[ -f "$STATE_FILE" ]]; then
  PREV_TAG="$(tr -d '[:space:]' < "$STATE_FILE")"
fi

cd "$APP_DIR"

echo "[deploy] Deploying tag: ${NEW_TAG} (previous: ${PREV_TAG:-<none>})"

# 1. 拉取目标成品镜像
IMAGE_TAG="$NEW_TAG" docker compose pull app

# 2. 更新容器（严禁使用 down -v，避免误删任何数据卷）
IMAGE_TAG="$NEW_TAG" docker compose up -d --no-deps app

# 3. 等待容器健康检查通过（最多 60 秒；兼容无 healthcheck 的容器）
CONTAINER_ID="$(docker compose ps -q app)"
if [[ -z "$CONTAINER_ID" ]]; then
  echo "[deploy] Failed to resolve container ID for service 'app'." >&2
else
  HEALTHY=0
  STABLE_RUNNING=0
  for i in $(seq 1 30); do
    STATE_INFO="$(docker inspect --format='{{if .State.Health}}has_health:{{.State.Health.Status}}{{else}}no_health:{{.State.Status}}{{end}}' "$CONTAINER_ID" 2>/dev/null || echo "unknown")"
    echo "[deploy] Health check (${i}/30): ${STATE_INFO}"
    case "$STATE_INFO" in
      has_health:healthy)
        HEALTHY=1
        break
        ;;
      no_health:running)
        STABLE_RUNNING=$((STABLE_RUNNING + 1))
        # 无 healthcheck 时连续 3 次（约 4~6 秒）保持 running 即视为启动成功
        if [[ "$STABLE_RUNNING" -ge 3 ]]; then
          HEALTHY=1
          break
        fi
        ;;
      has_health:unhealthy|*:exited|*:dead|*:restarting)
        break
        ;;
    esac
    sleep 2
  done

  if [[ "$HEALTHY" -eq 1 ]]; then
    echo "$NEW_TAG" > "$STATE_FILE"
    echo "[deploy] Success! Active tag is now: ${NEW_TAG}"
    exit 0
  fi
fi

# 4. 健康检查失败：仅当存在已验证的历史 sha tag 且与本次不同时自动回滚
if [[ -n "$PREV_TAG" && "$PREV_TAG" != "latest" && "$PREV_TAG" != "$NEW_TAG" ]]; then
  echo "[deploy] Health check FAILED! Rolling back to previous tag: ${PREV_TAG}" >&2
  IMAGE_TAG="$PREV_TAG" docker compose pull app || true
  IMAGE_TAG="$PREV_TAG" docker compose up -d --no-deps app
else
  echo "[deploy] Health check FAILED! No valid previous tag recorded for rollback (never falls back to overwritten :latest)." >&2
fi
exit 1

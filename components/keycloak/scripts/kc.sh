#!/usr/bin/env bash
# 在 keycloak 容器内执行 kcadm.sh，并自动登录 master realm。
# 用法：
#   ./scripts/kc.sh get realms
#   ./scripts/kc.sh create realms -s realm=demo -s enabled=true
set -euo pipefail

cd "$(dirname "$0")/.."

KCADM=/opt/keycloak/bin/kcadm.sh
CONTAINER="${KEYCLOAK_CONTAINER:-keycloak}"
SERVER="${KEYCLOAK_INTERNAL_URL:-http://localhost:8080}"
ADMIN_USER="${KEYCLOAK_ADMIN:-admin}"
ADMIN_PASSWORD="${KEYCLOAK_ADMIN_PASSWORD:-admin}"

docker compose exec -T "$CONTAINER" "$KCADM" config credentials \
  --server "$SERVER" --realm master \
  --user "$ADMIN_USER" --password "$ADMIN_PASSWORD" >/dev/null

docker compose exec -T "$CONTAINER" "$KCADM" "$@"

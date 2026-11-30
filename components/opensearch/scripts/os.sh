#!/usr/bin/env bash
# OpenSearch REST 调用封装（本机地址绕过系统代理）
# 用法：
#   ./scripts/os.sh GET /_cluster/health
#   ./scripts/os.sh PUT /demo '{"settings":{"number_of_shards":1}}'
#   ./scripts/os.sh POST /demo/_search '{"query":{"match_all":{}}}'
set -euo pipefail

BASE="${OPENSEARCH_URL:-http://localhost:19200}"
method="${1:?用法: os.sh <METHOD> <PATH> [JSON_BODY]}"
path="${2:?用法: os.sh <METHOD> <PATH> [JSON_BODY]}"
body="${3-}"

if [ -n "$body" ]; then
  exec curl -sS --noproxy '*' -X "$method" "$BASE$path" \
    -H 'Content-Type: application/json' -d "$body"
fi
exec curl -sS --noproxy '*' -X "$method" "$BASE$path"

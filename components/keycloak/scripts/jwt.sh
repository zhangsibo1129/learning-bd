#!/usr/bin/env bash
# 解码 JWT 的 payload（不校验签名，只用于观察 claims）
# 用法：echo "$TOKEN" | ./scripts/jwt.sh
set -euo pipefail

python3 -c 'import base64,json,sys
raw = sys.stdin.read().strip()
parts = raw.split(".")
if len(parts) < 2:
    raise SystemExit("输入不是 JWT")
p = parts[1] + "=" * (-len(parts[1]) % 4)
print(json.dumps(json.loads(base64.urlsafe_b64decode(p)), indent=2, ensure_ascii=False))'

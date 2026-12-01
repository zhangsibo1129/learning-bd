# 实验 02：OIDC Client 与 Token

**目标**：创建一个 OIDC 客户端，用密码模式拿到 access token，看懂 JWT claims，并验证 userinfo 和 JWKS。

## 步骤

### 1. 创建 public client

```bash
./scripts/kc.sh create clients -r demo \
  -s clientId=demo-app \
  -s enabled=true \
  -s publicClient=true \
  -s directAccessGrantsEnabled=true \
  -s 'redirectUris=["http://localhost:3000/*"]' \
  -s 'webOrigins=["*"]'
```

预期：

```
Created new client with id '<uuid>'
```

- `publicClient=true`：没有 client secret，适合浏览器/命令行实验。
- `directAccessGrantsEnabled=true`：允许用户名密码直接换 token，也就是 password grant。生产前端应使用 authorization code + PKCE。

确认配置：

```bash
./scripts/kc.sh get clients -r demo -q clientId=demo-app \
  --fields clientId,publicClient,directAccessGrantsEnabled
```

### 2. 用密码模式获取 token

```bash
TOKEN=$(curl -sS --noproxy '*' -X POST \
  http://localhost:18081/realms/demo/protocol/openid-connect/token \
  -d grant_type=password \
  -d client_id=demo-app \
  -d username=alice \
  -d password=alice | jq -r .access_token)

echo "${TOKEN:0:40}..."
```

预期：输出一段以 `eyJ...` 开头的 JWT。

### 3. 解码 JWT claims

```bash
echo "$TOKEN" | ./scripts/jwt.sh
```

预期（值会不同）：

```json
{
  "iss": "http://localhost:18081/realms/demo",
  "sub": "<alice 的 uuid>",
  "preferred_username": "alice",
  "azp": "demo-app",
  "realm_access": {
    "roles": [
      "offline_access",
      "default-roles-demo",
      "uma_authorization"
    ]
  },
  "exp": 1796056436,
  "iat": 1796056136
}
```

角色数组的顺序可能不同，内容一致即可。

重点：

- `iss`：签发者，必须和资源服务器配置的 issuer 一致。
- `sub`：用户唯一 ID，业务系统应该用它做外键，而不是 username。
- `azp`：哪个 client 换来的 token。
- `realm_access.roles`：Realm 级角色；实验 03 会加 `viewer`。
- `exp` / `iat`：过期时间和签发时间。

### 4. 用 access token 调 userinfo

```bash
curl -sS --noproxy '*' \
  -H "Authorization: Bearer $TOKEN" \
  http://localhost:18081/realms/demo/protocol/openid-connect/userinfo | jq
```

预期返回 `sub`、`preferred_username`、`email` 等用户信息。

### 5. 看 JWKS 公钥

```bash
curl -sS --noproxy '*' \
  http://localhost:18081/realms/demo/protocol/openid-connect/certs \
  | jq '{keys:[.keys[]|{kid,alg,kty,use}]}'
```

预期类似：

```json
{
  "keys": [
    { "kid": "...", "alg": "RS256", "kty": "RSA", "use": "sig" }
  ]
}
```

资源服务器用 `kid` 找到对应公钥验签，不需要每次请求都回调 Keycloak。

## 破坏性实验：错误密码

```bash
curl -sS --noproxy '*' -w '\nHTTP %{http_code}\n' -X POST \
  http://localhost:18081/realms/demo/protocol/openid-connect/token \
  -d grant_type=password \
  -d client_id=demo-app \
  -d username=alice \
  -d password=wrong
```

预期：

```json
{"error":"invalid_grant","error_description":"Invalid user credentials"}

HTTP 401
```

用户被禁用、client 没开 direct access grants、Realm 写错，都会得到类似的 `invalid_grant`，要逐项排查。

## 自检

1. access token、ID token、refresh token 各自做什么？
2. 为什么 `sub` 比 `username` 更适合做业务外键？
3. public client 和 confidential client 的区别？
4. 资源服务器为什么用 JWKS 验签，而不是每次请求都问 Keycloak？
5. password grant 在生产环境的风险是什么？

# 实验 03：角色、组与 Token 声明

**目标**：用组批量授予角色，把组/角色写进 token，并观察“旧 token 不会立刻失效”这个经典问题。

## 步骤

### 1. 创建 Realm 角色和组

```bash
./scripts/kc.sh create roles -r demo -s name=viewer
./scripts/kc.sh create groups -r demo -s name=analysts
```

预期：

```
Created new role with id 'viewer'
Created new group with id '<uuid>'
```

把角色授予组：

```bash
./scripts/kc.sh add-roles -r demo --gname analysts --rolename viewer
```

没有输出就是成功。

### 2. 把 alice 加入组

```bash
USER_ID=$(./scripts/kc.sh get users -r demo -q username=alice \
  --fields id --format csv --noquotes)

GROUP_ID=$(./scripts/kc.sh get groups -r demo -q search=analysts \
  --fields id --format csv --noquotes)

./scripts/kc.sh update users/$USER_ID/groups/$GROUP_ID -r demo -n
```

验证：

```bash
./scripts/kc.sh get users/$USER_ID/groups -r demo --fields name,path
```

预期：

```json
[ {
  "name" : "analysts",
  "path" : "/analysts"
} ]
```

### 3. 看 token 里的角色

```bash
TOKEN=$(curl -sS --noproxy '*' -X POST \
  http://localhost:18081/realms/demo/protocol/openid-connect/token \
  -d grant_type=password \
  -d client_id=demo-app \
  -d username=alice \
  -d password=alice | jq -r .access_token)

echo "$TOKEN" | ./scripts/jwt.sh | jq '.realm_access.roles'
```

预期包含 `viewer`（顺序可能不同）：

```json
[
  "viewer",
  "offline_access",
  "default-roles-demo",
  "uma_authorization"
]
```

alice 没有直接被授予 `viewer`，角色是从 `analysts` 组继承来的。

### 4. 把组写进 token

默认 token 里没有 `groups`。给 client 加一个 group membership mapper：

```bash
CLIENT_ID=$(./scripts/kc.sh get clients -r demo -q clientId=demo-app \
  --fields id --format csv --noquotes)

./scripts/kc.sh create clients/$CLIENT_ID/protocol-mappers/models -r demo \
  -s name=groups \
  -s protocol=openid-connect \
  -s protocolMapper=oidc-group-membership-mapper \
  -s 'config."claim.name"=groups' \
  -s 'config."full.path"=false' \
  -s 'config."id.token.claim"=true' \
  -s 'config."access.token.claim"=true' \
  -s 'config."userinfo.token.claim"=true'
```

预期：

```
Created new model with id '<uuid>'
```

重新换 token：

```bash
TOKEN=$(curl -sS --noproxy '*' -X POST \
  http://localhost:18081/realms/demo/protocol/openid-connect/token \
  -d grant_type=password \
  -d client_id=demo-app \
  -d username=alice \
  -d password=alice | jq -r .access_token)

echo "$TOKEN" | ./scripts/jwt.sh | jq '{roles:.realm_access.roles, groups}'
```

预期：

```json
{
  "roles": ["viewer", "offline_access", "default-roles-demo", "uma_authorization"],
  "groups": ["analysts"]
}
```

`full.path=false` 时组名是 `analysts`；设为 `true` 会变成 `/analysts`。

## 破坏性实验：移除角色后旧 token 仍然有效

先保存一个旧 token：

```bash
OLD_TOKEN=$(curl -sS --noproxy '*' -X POST \
  http://localhost:18081/realms/demo/protocol/openid-connect/token \
  -d grant_type=password \
  -d client_id=demo-app \
  -d username=alice \
  -d password=alice | jq -r .access_token)
```

从组里移除 `viewer`：

```bash
./scripts/kc.sh remove-roles -r demo --gname analysts --rolename viewer
```

再换一个新 token：

```bash
NEW_TOKEN=$(curl -sS --noproxy '*' -X POST \
  http://localhost:18081/realms/demo/protocol/openid-connect/token \
  -d grant_type=password \
  -d client_id=demo-app \
  -d username=alice \
  -d password=alice | jq -r .access_token)
```

分别看两个 token 的角色：

```bash
echo "$OLD_TOKEN" | ./scripts/jwt.sh | jq '.realm_access.roles'
echo "$NEW_TOKEN" | ./scripts/jwt.sh | jq '.realm_access.roles'
```

预期：

- 旧 token 仍然包含 `viewer`；
- 新 token 不再包含 `viewer`。

原因：access token 是**自包含**的，角色在签发时写进了 JWT；在 `exp` 到期之前，资源服务器只看签名和 claims，不会回查 Keycloak。撤销权限只影响之后签发的 token。

恢复角色：

```bash
./scripts/kc.sh add-roles -r demo --gname analysts --rolename viewer
```

生产影响：要缩短这个窗口，需要缩短 access token 生命周期、使用 refresh token 轮换、对高风险操作做 token introspection 或实时授权判定（例如查 OpenFGA）。

## 自检

1. Realm role 和 client role 的区别？
2. Group 和 Role 的关系？为什么用组授权更好维护？
3. 为什么移除角色后旧 token 仍然有效？
4. 有哪几种方式可以让权限变更更快生效？
5. Keycloak 的组/角色如何与 OpenFGA 的 tuple 配合？

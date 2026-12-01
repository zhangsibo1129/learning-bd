# 实验 01：启动、Realm、用户

**目标**：启动 Keycloak，理解 Realm 的隔离作用，并用 Admin CLI 创建一个业务 Realm 和用户。

## 步骤

### 1. 启动并健康检查

```bash
cd components/keycloak
docker compose up -d
docker compose ps
```

预期：`keycloak-db` 为 `healthy`，`keycloak` 为 `Up`，端口映射包含 `18081->8080` 和 `19000->9000`。

```bash
curl -sS --noproxy '*' http://localhost:19000/health/ready | jq
```

预期：

```json
{
  "status": "UP",
  "checks": []
}
```

### 2. 看 master Realm

```bash
curl -sS --noproxy '*' http://localhost:18081/realms/master | jq -c '{realm, notBefore}'
```

预期：

```json
{"realm":"master","notBefore":null}
```

`master` 是管理域，用来管理其他 Realm；业务用户不要放在这里。

### 3. 打开 Admin Console

```bash
open http://localhost:18081/admin/
```

用 `admin` / `admin` 登录，左上角 Realm 下拉里目前只有 `master`。

### 4. 创建业务 Realm

```bash
./scripts/kc.sh create realms -s realm=demo -s enabled=true
```

预期：

```
Created new realm with id 'demo'
```

`kc.sh` 每次执行会先打印一行 `Logging into http://localhost:8080 ...`，这是正常的。

### 5. 创建用户并设置密码

```bash
./scripts/kc.sh create users -r demo \
  -s username=alice \
  -s enabled=true \
  -s email=alice@example.com \
  -s firstName=Alice \
  -s lastName=Demo
```

预期：

```
Created new user with id '<uuid>'
```

设置密码：

```bash
./scripts/kc.sh set-password -r demo --username alice --new-password alice
```

没有输出就是成功。

### 6. 验证

```bash
./scripts/kc.sh get users -r demo -q username=alice --fields username,enabled,email
```

预期：

```json
[ {
  "username" : "alice",
  "enabled" : true,
  "email" : "alice@example.com"
} ]
```

再到 Admin Console 里把左上角 Realm 切到 `demo`，在 **Users** 里能看到 `alice`。

## 破坏性实验：重复创建 Realm

```bash
./scripts/kc.sh create realms -s realm=demo -s enabled=true
```

预期：退出码为 `1`，输出：

```
Conflict detected. See logs for details
```

Realm 名在 Keycloak 里是唯一的。要重来可以删掉：

```bash
./scripts/kc.sh delete realms/demo -r master
```

或者彻底重置：

```bash
docker compose down -v
docker compose up -d
```

## 自检

1. `master` Realm 和 `demo` Realm 的边界是什么？
2. Realm、User、Credential 三者的关系？
3. 为什么业务用户不应该建在 `master` 里？
4. `KC_BOOTSTRAP_ADMIN_USERNAME/PASSWORD` 在什么时候生效？

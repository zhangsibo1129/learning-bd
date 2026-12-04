# 实验 01：启动与基本鉴权

**目标**：启动 OPA，加载用户数据，读懂 `equipment.authz.allow` 的三条放行规则和 `deny_reason`。

## 1. 启动并确认策略加载

```bash
docker compose up -d
./scripts/opa.sh health
```

预期：

```text
health: {}
```

首次启动会拉取 `linux/amd64` 镜像；Apple Silicon 上由 Rosetta 运行。

```bash
./scripts/opa.sh policies
```

预期列出四个 id（顺序不固定）：

```text
policies/01-authz.rego
policies/02-rowfilter.rego
policies/03-masking.rego
policies/04-limits.rego
```

## 2. 加载用户数据

```bash
./scripts/opa.sh bootstrap
```

预期三条 `HTTP 204`。

```bash
./scripts/opa.sh get-data users/alice
```

预期：

```json
{
  "result": {
    "factory_id": "FT-001",
    "role": "maintainer"
  }
}
```

`data/users.json` 里有四类用户：`bob` 管理员、`alice` FT-001 维护员、`carol` FT-002 只读、`dave` 财务。

## 3. 看三条放行规则

打开 [policies/01-authz.rego](../policies/01-authz.rego)：

1. 管理员：`user.role == "admin"`，不看工厂；
2. 读：任意角色读自己工厂；
3. 写：只有 `maintainer` 写自己工厂。

任何一条成立，`allow` 为 true；都不成立时由 `default allow := false` 兜底。

## 4. 逐个查询

管理员跨厂读：

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"bob","action":"read","resource":{"factory_id":"FT-999"}}'
```

预期：

```json
{
  "result": true
}
```

维护员读本厂：

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"alice","action":"read","resource":{"factory_id":"FT-001"}}'
```

预期 `{"result": true}`。

维护员读别厂：

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"alice","action":"read","resource":{"factory_id":"FT-002"}}'
```

预期 `{"result": false}`。

维护员写本厂：

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"alice","action":"write","resource":{"factory_id":"FT-001"}}'
```

预期 `{"result": true}`。

只读用户写本厂：

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"carol","action":"write","resource":{"factory_id":"FT-002"}}'
```

预期 `{"result": false}`。

未知用户读：

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"mallory","action":"read","resource":{"factory_id":"FT-001"}}'
```

预期 `{"result": false}`。

## 5. 查看拒绝原因

```bash
./scripts/opa.sh query equipment/authz/deny_reason '{"user":"alice","action":"read","resource":{"factory_id":"FT-002"}}'
```

预期：

```json
{
  "result": [
    "user=alice action=read factory=FT-002 被拒绝"
  ]
}
```

`deny_reason` 是 `contains` 形式的集合规则；拒绝时集合里有消息，放行时为空数组。

## 破坏性实验：畸形 input 让拒绝原因消失

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"alice","action":"read"}'
```

预期 `{"result": false}`：缺少 `resource` 时三条规则都不成立，`default` 兜底。

```bash
./scripts/opa.sh query equipment/authz/deny_reason '{"user":"alice","action":"read"}'
```

预期：

```json
{
  "result": []
}
```

原因：`sprintf` 里引用了未定义的 `input.resource.factory_id`，这条规则不成立，集合为空。生产策略应使用 `object.get(input.resource, "factory_id", "<unknown>")` 兜底，否则审计链路会缺原因。

## 自检

1. `{"result": false}` 与 `{}` 分别代表什么？
2. `default allow := false` 和“某条 allow 规则不成立”是什么关系？
3. 为什么管理员规则不需要 `input.resource`？
4. `deny_reason` 为什么在畸形输入下是空数组？如何修复？
5. 把 `user.role == "admin"` 改成 `user.role != "viewer"` 会发生什么？先想，再改，改完记得还原。

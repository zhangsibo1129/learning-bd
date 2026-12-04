# 实验 04：失败关闭与 PEP 边界

**目标**：验证配置或数据缺失时策略是否默认拒绝，并明确 OPA 只做判定、不认证、不执行。

## 1. 用户数据被清空

```bash
./scripts/opa.sh put-json users '{}'
```

预期 `HTTP 204`。

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"bob","action":"read","resource":{"factory_id":"FT-999"}}'
./scripts/opa.sh query equipment/rowfilter/filter '{"user":"bob"}'
./scripts/opa.sh query equipment/masking/masked_columns '{"user":"bob"}'
```

预期：

| 查询 | 结果 |
| --- | --- |
| `authz/allow` | `false` |
| `rowfilter/filter` | `{"match_none": true}` |
| `masking/masked_columns` | 三个敏感列全部掩码 |

三个包都失败关闭：用户不存在时既拿不到权限，也拿不到数据和原值。

恢复：

```bash
./scripts/opa.sh bootstrap
```

## 2. 上限配置丢失

```bash
./scripts/opa.sh put-json limits '{}'
./scripts/opa.sh query equipment/limits/allow '{"count":80}'
./scripts/opa.sh query equipment/limits/deny_reason '{"count":80}'
```

预期 `false`，以及：

```json
{
  "result": "批量条数 80 超过上限 0"
}
```

`default max_batch := 0` 保证配置丢失时不是“无限放行”。恢复：

```bash
./scripts/opa.sh bootstrap
```

## 3. 破坏性实验：伪造 input.user

```bash
./scripts/opa.sh query equipment/authz/allow '{"user":"bob","action":"write","resource":{"factory_id":"FT-999"}}'
```

预期 `{"result": true}`。

这不是策略漏洞，而是边界提醒：OPA 不验证调用者身份，`input.user` 完全由 PEP 提供。如果 PEP 直接把客户端传来的 `user` 字段塞进 input，任何人都能冒充管理员。

正确链路是：Keycloak 校验 token，PEP 从已验证 token 的 `sub` 或 `preferred_username` 构造 `input.user`，再调用 OPA。OPA 只对“可信输入”做判定。

## 4. OPA 不做什么

| 职责 | 由谁负责 | OPA 的行为 |
| --- | --- | --- |
| 认证、签发 token | Keycloak | 不参与 |
| 对象级关系（这张表/设备归谁） | OpenFGA | 不参与，由 PEP 先查 |
| 行过滤、列掩码、动作判定 | OPA | 返回决策对象 |
| 执行 WHERE、列脱敏、拒绝请求 | 查询引擎 / Go Runtime（PEP） | 不参与 |
| 保存业务数据 | PostgreSQL / StarRocks / 数据湖 | 不参与 |

PEP 拿到行过滤决策后，必须参数化拼 SQL，不能把 OPA 返回的字符串直接拼进 SQL；拿到列掩码决策后，要在投影阶段替换列值。

## 自检

1. 用户数据清空后，三个包分别输出什么？为什么都安全？
2. `limits` 丢失时 `max_batch` 为什么是 0 而不是无限大？
3. 为什么 OPA 不验证 `input.user`？这个责任在谁？
4. OPA 与 PEP 各自负责什么？
5. 行/列策略与 OpenFGA 的对象权限如何组合？为什么不能用一个替代另一个？

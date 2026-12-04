# OPA 组件实验包

独立学习用：`openpolicyagent/opa:1.9.0` 单节点策略服务，REST 端口 `18181`，策略目录 `policies/`。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 通用策略引擎，用 Rego 把“谁能对什么做什么”写成可测试、可版本化的决策 |
| 解决什么 | 行过滤、列掩码、动作判定、批量上限、跨系统统一策略 |
| 不解决什么 | 不认证身份、不存业务数据、不执行裁剪、不维护对象关系图 |
| 和相邻组件的边界 | Keycloak 回答“你是谁”；OpenFGA 回答“对某个对象有没有关系”；OPA 回答“能看哪些行/列、能否做这个动作”；查询引擎或 Go Runtime 是最终执行者（PEP） |

许可证：Apache-2.0，可商业使用。

> 镜像注意：OPA 官方只发布 `linux/amd64`，Apple Silicon 通过 `platform: linux/amd64` 走 Rosetta。镜像基于 distroless，没有 `/bin/sh`、`curl`、`wget`，所以 compose 不配置 healthcheck，就绪判断由脚本轮询 `GET /health`。日志里的 `OPA is out of date` 是版本检查提示，不影响实验。

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| 决策（Decision） | 一次查询的答案，例如 `allow = true` | OPA 只给答案，不执行 |
| 策略（Policy） | 用 Rego 写的规则集合 | 可以热更新，但错误重载会保留旧版本 |
| 规则（Rule） | `allow if { ... }` 形式的判断 | 规则体不成立不等于返回 false，取决于是否有 `default` |
| 包（Package） | 规则的命名空间，映射到 `/v1/data/<package>/<rule>` | 包名和策略 id 不是一回事 |
| default | 为规则提供兜底值，失败关闭的关键 | `default allow := false` 让结果始终有值 |
| input | 每次查询传入的上下文（用户、动作、资源） | 不落库，也不自动校验 |
| data | OPA 内存中的事实数据（用户、掩码配置） | 通过 API 写入的数据重启即丢失 |
| PEP | Policy Enforcement Point，真正裁剪或拒绝的一方 | OPA 不是 PEP，不碰业务数据 |
| Bundle | 打包分发的策略与数据 | 生产常用，本实验直接用目录和 REST |

## 3. 快速开始

```bash
cd components/opa
docker compose up -d
./scripts/opa.sh health
./scripts/opa.sh bootstrap
./scripts/opa.sh policies
```

预期 `health: {}`，三条 `HTTP 204`，并列出四个策略 id。

| 命令 | 用途 |
| --- | --- |
| `./scripts/opa.sh health` | 轮询 `GET /health` |
| `./scripts/opa.sh bootstrap` | 把 `data/*.json` 写入 `data.users`、`data.masking`、`data.limits` |
| `./scripts/opa.sh policies` | 列出已加载策略 id |
| `./scripts/opa.sh query <path> '<input-json>'` | 调用 `POST /v1/data/<path>`，自动包 `input` |
| `./scripts/opa.sh get-data <path>` | 读取 data 文档 |
| `./scripts/opa.sh put-data <path> <file>` | 用文件覆盖写入数据 |
| `./scripts/opa.sh put-json <path> '<json>'` | 用内联 JSON 覆盖写入数据 |
| `./scripts/opa.sh put-policy <name> <file>` | 动态上传策略 |
| `./scripts/opa.sh delete-policy <name>` | 删除动态策略 |
| `./scripts/opa.sh logs` / `clean` | 查看日志 / 删除容器 |

策略文件通过 `--watch /policies` 自动重载；数据通过 REST 写入，立即生效。

## 4. 实验清单

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-decide.md) | 启动与基本鉴权 | allow/deny_reason、同厂与跨厂、失败关闭 |
| [02](labs/02-rowfilter-and-masking.md) | 行过滤与列掩码 | 决策对象如何被 PEP 翻译成 WHERE 与列脱敏 |
| [03](labs/03-hot-reload.md) | 策略与数据热更新 | `--watch`、REST 写数据、动态策略、错误重载 |
| [04](labs/04-fail-closed-and-pep.md) | 失败关闭与 PEP 边界 | 数据缺失、配置为 0、OPA 不执行、不认证 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 与 Keycloak / OpenFGA 的分工

```text
Keycloak  → 签发 token（你是谁）
    ↓
PEP（查询引擎 / Go Runtime）
    ├── 从 token 的 sub 构造 input.user
    ├── OpenFGA Check/ListObjects → 对象级关系（能否打开这张表/这个设备）
    └── OPA POST /v1/data/... → 行过滤、列掩码、动作与批量上限
    ↓
执行：WHERE 条件、列脱敏、拒绝请求
```

- OPA 不认证、不读业务数据、不执行裁剪；
- `input.user` 必须来自可信 token，不能直接采信客户端传入的值；
- OpenFGA 管对象关系，OPA 管行/列/动作，两者串联而不是互相替代；
- 跨系统统一策略是 OPA 的主要价值：同一份 Rego 可以同时服务 SQL 引擎、Go Runtime 和导出任务。

## 6. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| 拉镜像慢或失败 | 使用代理：`HTTPS_PROXY=http://127.0.0.1:7890 docker compose up -d` |
| 启动提示平台不匹配 | 正常现象，官方镜像只有 `linux/amd64`，Apple Silicon 走 Rosetta |
| `docker compose exec opa sh` 失败 | 镜像没有 shell；用 `./scripts/opa.sh logs` 和 REST API |
| `health` 一直失败 | 确认 `18181` 未被占用；看 `docker compose logs --tail=100 opa` |
| 查询返回 `{}` | 路径写错、包名不对或策略加载失败；先跑 `policies` 和看日志 |
| 查询返回 `{"result": false}` | 规则已定义且判定为 false；与 `{}`（未定义）不同 |
| 改了策略文件不生效 | 只有 `/policies` 目录被 watch；确认日志出现 `Processed file watch event`，且没有 `rego_parse_error` |
| 重启后数据消失 | `data.*` 在内存里，重新执行 `bootstrap` |
| 日志频繁提示 OPA 版本过期 | 只是版本检查，不影响实验 |

## 7. 完成标准

能不看文档回答：

- `default allow := false` 与“某条 allow 规则不成立”是什么关系？
- `{"result": false}` 和 `{}` 分别代表什么？
- 行过滤的 `all` / `factory_id` / `match_none` 分别翻译成什么 SQL？
- 为什么 OPA 不负责裁剪数据？PEP 在哪里？
- 策略语法错误时为什么请求仍返回旧结果？风险是什么？
- 为什么行/列策略与 OpenFGA 的对象权限要分开？

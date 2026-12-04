# Apache Ranger 组件实验包

独立学习用：`apache/ranger:2.9.0`（Admin）+ `apache/ranger-db:2.9.0`（PostgreSQL）+ `apache/ranger-solr:2.9.0`（审计存储），Admin UI `18080`，Solr `18983`。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 集中式细粒度授权与审计框架：策略在 Ranger Admin 统一管理，由嵌入受保护系统的插件执行并产生审计 |
| 解决什么 | Hive/Spark/HDFS/Kafka 等数据生态的资源/动作授权、行过滤、列掩码、策略版本下发、访问审计 |
| 不解决什么 | 不认证身份、不存业务数据、不自己裁剪数据；没有插件或 PDP 时，它只是策略控制面 |
| 和相邻组件的边界 | Keycloak 回答“你是谁”；OpenFGA 回答“对某个对象有没有关系”；OPA 直接返回行/列/动作判定；Ranger 面向数据湖生态，管理策略并把策略下发给插件，插件才是 PEP |

许可证：Apache-2.0，可商业使用。三个镜像都同时提供 `linux/amd64` 和 `linux/arm64`。

> 启动注意：Admin 首次启动要初始化数据库并执行 `setup.sh`，通常需要 1–3 分钟；期间 `/login.jsp` 可能返回 502/空响应，`./scripts/rg.sh health` 会持续重试。
>
> 默认登录：`admin / rangerR0cks!`（来自 compose 里的 `RANGER_DB_PASSWORD`）。
>
> Ranger 首次启动会自动创建 `dev_hdfs`、`dev_hive`、`dev_kafka` 等示例服务；创建服务时还会自动生成一组 `all - ...` 默认策略，`bootstrap` 会把它们删掉，避免与实验策略混淆。

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| Service Def | 服务类型模板，定义资源层级和可用动作 | 不是服务实例，`hive`/`hdfs` 是模板 |
| Service | 某个具体系统的实例，例如 `equipment_hive` | 服务配置里的账号密码用于插件鉴权，不用于登录 UI |
| Policy | 资源 + 用户/组/角色 + 访问类型 | 同一资源集在同一个服务下只能有一条策略 |
| policyItems | 普通放行项 | 空数组时该策略不授予任何权限 |
| denyPolicyItems | 显式拒绝项 | 拒绝优先于放行 |
| rowFilterPolicyItems | 放行并附带行过滤表达式 | 表达式由插件拼进查询，Ranger 不执行 |
| dataMaskPolicyItems | 放行并附带列掩码类型 | 掩码由插件在投影阶段执行 |
| policyVersion | 服务级策略版本 | 插件用 `lastKnownVersion` 做增量；版本没变返回 304 |
| Plugin | 嵌入 Hive/Spark 等系统的执行者（PEP） | 本实验不部署插件，所以没有真实访问判定与访问审计 |
| Audit | 插件访问审计写 Solr；Admin 的策略下发审计写数据库 | 两者不是一回事 |
| Tag Service | 基于标签的策略服务，如 `<service>_tag` | 创建服务时自动生成，本实验不展开 |

## 3. 快速开始

```bash
cd components/ranger
docker compose up -d
./scripts/rg.sh health
./scripts/rg.sh bootstrap
./scripts/rg.sh policies equipment_hive
```

预期 `health` 打印 Admin 与 Solr 地址，`bootstrap` 依次创建 3 个组、4 个用户、1 个 Hive 服务、3 条策略，并删掉 9 条默认策略。

| 地址 | 用途 |
| --- | --- |
| `http://127.0.0.1:18080` | Ranger Admin UI / REST API |
| `http://127.0.0.1:18983` | Solr，`ranger_audits` core |

常用命令：

```bash
./scripts/rg.sh health
./scripts/rg.sh bootstrap          # 组、用户、服务、策略（幂等）
./scripts/rg.sh services           # 服务实例
./scripts/rg.sh groups             # 用户组
./scripts/rg.sh users              # 用户及其组
./scripts/rg.sh policies [service] # 策略列表
./scripts/rg.sh policy <id>        # 策略详情
./scripts/rg.sh download <service> [lastKnownVersion]
./scripts/rg.sh audit              # 查 Solr 访问审计
./scripts/rg.sh solr               # core 与 ping
./scripts/rg.sh api GET /service/public/v2/api/servicedef
./scripts/rg.sh clean              # 删除容器与数据库卷
```

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-login.md) | 启动与登录 | 三容器职责、默认服务、Admin 认证 |
| [02](labs/02-users-groups-service-policy.md) | 用户、组、服务与策略 | 服务建模、行过滤、列掩码、显式拒绝 |
| [03](labs/03-policy-distribution.md) | 策略下发与版本 | 插件载荷、`lastKnownVersion`、304、匿名下载限制 |
| [04](labs/04-audit-and-boundary.md) | 审计与 PEP 边界 | Solr 审计与 DB 下发审计、无插件时的边界 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 与 Keycloak / OpenFGA / OPA 的分工

```text
Keycloak（认证，签发 token）
    ↓
PEP：查询引擎 / Go Runtime
    ├── 从 token 得到用户与组
    ├── OpenFGA：对象级关系（能否打开这张表 / 这个设备）
    ├── OPA：通用行/列/动作判定（Rego）
    └── Ranger：数据湖生态的策略控制面
            └── 插件（Hive/Spark/Trino…）下载策略并在本地执行
    ↓
执行：WHERE 条件、列掩码、拒绝请求、写审计
```

- Ranger Admin 只管理策略，不参与每次请求判定；
- 本实验没有部署 Hive/Spark 插件，因此验证的是“策略建模 + 下发契约 + 审计配置”，不是真实 SQL 裁剪；
- 需要直接可执行的判定时，用 [OPA 实验包](../opa/README.md)；
- 需要对象级关系判定时，用 OpenFGA；
- 三者可以串联：OpenFGA 先判对象关系，Ranger/OPA 再判行、列、动作。

## 6. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| 拉镜像慢或失败 | 使用代理：`HTTPS_PROXY=http://127.0.0.1:7890 docker compose up -d` |
| `health` 长时间失败 | 首次 setup 需要 1–3 分钟；`docker compose logs --tail=100 ranger-admin` |
| 登录 401 | 默认 `admin / rangerR0cks!`；密码来自 compose 的 `RANGER_DB_PASSWORD` |
| 创建策略报 `Group name ... does not exist` | 先创建用户组；策略里的组/用户必须已存在于 Ranger |
| 创建策略报 `Another policy already exists for matching resource` | 同一服务下同一资源集只能有一条策略；把 deny/rowfilter/allow 合并到同一条 |
| `./scripts/rg.sh download` 报 `Unauthenticated access not allowed` | 匿名下载端点被 Spring 放行但业务层拒绝；用 `secure` 端点（脚本已处理）或插件凭证 |
| Solr `collections` API 报 400 | 镜像是 standalone Solr，用 `cores` API；`rg.sh solr` 已处理 |
| 策略改了但插件没变 | 检查 `policyVersion` 是否增加；`lastKnownVersion` 等于当前版本时返回 304 |
| 审计查询为空 | Solr 只接收插件访问审计；没有插件就没有访问记录；下发审计在 `x_policy_export_audit` |
| 想彻底重来 | `./scripts/rg.sh clean`，再 `docker compose up -d` |

## 7. 完成标准

能不看文档回答：

- Service Def、Service、Policy 三者是什么关系？
- 行过滤和列掩码分别由谁执行？Ranger 执行了吗？
- 为什么同一资源集不能建两条策略？deny 和 allow 如何共存？
- `lastKnownVersion` 与 `policyVersion` 如何配合实现增量下发？
- 为什么 Solr 里没有访问审计？`x_policy_export_audit` 记录的是什么？
- Ranger 与 OPA、OpenFGA、Keycloak 的边界分别在哪？

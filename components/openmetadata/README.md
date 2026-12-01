# OpenMetadata 组件实验包

独立学习用：OpenMetadata 1.13.7 单节点，Web UI / API `18585`，元数据库 PostgreSQL `15432`，搜索引擎 OpenSearch `19300`。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 元数据目录与治理平台：统一登记数据资产、字段、血缘、标签、术语与质量结果，并提供搜索 |
| 解决什么 | 数据资产可发现、可理解、可追溯；跨系统血缘与影响分析；分类分级与术语统一 |
| 不解决什么 | 不存业务数据、不执行查询、不做在线鉴权判定，也不是调度引擎 |
| 和相邻组件的边界 | Marquez 只做血缘事件存储与查询；OpenMetadata 是完整目录，血缘只是其中一类实体；权限判定交给 OpenFGA/OPA |

许可证：Apache-2.0。本实验的搜索后端使用 Apache-2.0 的 OpenSearch，不使用 Elastic License 2.0 的 Elasticsearch。

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| Service | 一类数据源的连接配置，如 Postgres、Kafka | 是"连接"，不是数据本身 |
| Database | 服务下的库 | FQN 会带上 Service 名 |
| DatabaseSchema | 库下的 schema | Postgres 的 `public` 就是一层 schema |
| Table | 表实体，包含列、所有者、标签 | 表存在于 OpenMetadata 元数据库，不是业务库 |
| Column | 表字段，可单独打标签、写描述 | 列级血缘挂在列上 |
| Lineage | 实体间的上下游关系 | 手工/采集写入，不是自动推导 |
| Classification | 分类容器，如 `PII`、`Confidential` | 不是标签本身 |
| Tag | 分类下的具体标签，如 `Confidential.Cost` | 打标签是治理动作，不改变数据权限 |
| Glossary / Term | 业务术语表与术语 | 用于统一口径，与标签是两套体系 |
| Search Index | 目录的检索索引 | 由 OpenMetadata 自己维护，不是业务索引 |
| Ingestion | 采集/分析流水线，通常由 Airflow 执行 | 本实验不部署 Airflow，手工通过 API 建模 |

FQN 规则：`service.database.schema.table`，例如 `equipment_platform_pg.equipment.public.equipment`。

## 3. 快速开始

```bash
cd components/openmetadata
docker compose up -d --wait
./scripts/om.sh health
```

- Web UI / API：`http://localhost:18585`
- 默认管理员：`admin@open-metadata.org` / `admin`
- 管理端口：`18586`
- 元数据库：`127.0.0.1:15432`，库 `openmetadata_db`，用户 `openmetadata_user`
- 搜索：`http://localhost:19300`

常用命令：

```bash
./scripts/om.sh login                                  # 查看登录响应
./scripts/om.sh token                                  # 打印 access token
./scripts/om.sh api GET /api/v1/system/version
./scripts/om.sh api GET '/api/v1/tables?limit=10'
./scripts/om.sh clean                                  # 删除容器与数据卷
```

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-catalog.md) | 启动与资产建模 | Service → Database → Schema → Table 的层级与 FQN |
| [02](labs/02-lineage.md) | 表级与列级血缘 | 血缘写入、上下游查询、断链影响 |
| [03](labs/03-tags-and-glossary.md) | 分类、标签与术语 | 治理元数据如何挂到表和列上 |
| [04](labs/04-search-and-impact.md) | 搜索与影响分析 | 索引检索、按标签过滤、删除后的索引变化 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| `docker compose up` 拉镜像失败 | 使用代理：`HTTPS_PROXY=http://127.0.0.1:7890 docker compose up -d` |
| server 一直不 healthy | `docker compose logs --tail=150 metadata-server`；首次启动要跑数据库迁移，通常需要 1～3 分钟 |
| 日志报搜索连接失败 | 确认 `SEARCH_TYPE=opensearch`、`ELASTICSEARCH_HOST=metadata-search`；OpenSearch 必须先 healthy |
| 日志报 Airflow / pipeline 错误 | 本实验用 `NoopClient` 关闭了采集服务，属预期；需要真实采集时再补 Airflow |
| 登录返回 401 | 默认 `admin@open-metadata.org` / `admin`；1.13 要求密码先 Base64 编码，`om.sh` 已处理，手工 `curl` 时要自己编码 |
| `curl` 返回空或 502 | 系统代理拦截 localhost：用 `./scripts/om.sh`（已 `--noproxy '*'`） |
| 创建的实体查不到 | 检查 FQN 层级是否完整，`name` 在同一父级下必须唯一 |
| 想彻底重来 | `./scripts/om.sh clean` 会删除元数据库与搜索索引 |

## 6. 与 Iceberg / 血缘链路的关系

OpenMetadata 可以作为平台的统一目录层：

- 上游：Flink/SeaTunnel/StarRocks 的元数据通过采集器（需 Airflow）或直接调用实体/血缘 API 登记；
- 下游：为 BI、Agent、数据地图提供"这张表是什么、字段含义、来源与去向"的查询能力。

本实验只验证手工建模与查询，不包含采集器（Ingestion）。接入真实数据源时需要额外部署 Airflow 并配置 ingestion pipeline，属于后续集成项；OpenLineage 事件也需要先转换成 OpenMetadata 的实体与血缘 API 调用，不能直接互通。

## 7. 完成标准

能不看文档回答：

- Service / Database / Schema / Table 的层级与 FQN 规则？
- 表级血缘和列级血缘分别描述什么？
- Classification 与 Tag 的区别？
- 标签能阻止谁访问数据吗？
- 为什么搜索索引不是元数据的权威存储？
- 为什么 OpenMetadata 不适合替代 OpenFGA/OPA 做在线授权？

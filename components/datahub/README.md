# DataHub 组件实验包

独立学习用：DataHub v1.9.1（GMS + Frontend），GMS `19080`，UI `19002`，元数据库 MySQL `13306`，搜索 OpenSearch `19310`，事件总线 Kafka（仅容器内）。

## 1. 定位卡片

| 问题 | 回答 |
| --- | --- |
| 它是什么 | 元数据平台：以实体 + 切面（Aspect）模型登记数据资产、字段、血缘、标签、术语与域，并提供搜索和图谱查询 |
| 解决什么 | 数据发现、端到端血缘、影响分析、治理元数据统一 |
| 不解决什么 | 不存业务数据、不执行查询、不做在线鉴权，也不是调度系统 |
| 和相邻组件的边界 | OpenMetadata 是同类竞品（二选一）；Marquez 只做血缘；OpenFGA/OPA 才做授权判定 |

许可证：DataHub 及其依赖（MySQL、Kafka、OpenSearch）均为 Apache-2.0 或其兼容许可证，符合本项目"完全开源 + 商业友好"约束。

## 2. 核心抽象

| 概念 | 一句话理解 | 容易误解的点 |
| --- | --- | --- |
| Entity | 用 URN 唯一标识的资产，如 dataset、dataJob、dashboard | 不是业务库里的表，只是元数据登记 |
| URN | 全局标识，如 `urn:li:dataset:(urn:li:dataPlatform:postgres,库.schema.表,PROD)` | 大小写、层级、平台名都要精确 |
| Aspect | 实体上的一个切面，如 `schemaMetadata`、`upstreamLineage` | 一次写入只提交一个 aspect |
| MCP | Metadata Change Proposal，写入变更的请求体 | 不是业务事件，不会触发业务动作 |
| MCE / MCL | Kafka 上的变更事件 / 变更日志 | GMS 收到 MCP 后经 Kafka 异步落到 MySQL 与 OpenSearch |
| GMS | 元数据服务，提供 REST 与 GraphQL | 写入是异步生效的，不是立即可查 |
| Frontend | 浏览器 UI | 默认账号 `datahub` / `datahub` |
| Ingestion | 采集框架（Python/CLI） | 本实验不部署，改为手工调 REST |

## 3. 快速开始

```bash
cd components/datahub
docker compose up -d
./scripts/dh.sh health
```

- GMS：`http://localhost:19080`
- UI：`http://localhost:19002`（`datahub` / `datahub`）
- 搜索集群：`http://localhost:19310`

首次启动顺序：MySQL / Kafka / OpenSearch → `system-update`（建库、建索引、建 Topic，执行完以 `Exited (0)` 退出）→ GMS → Frontend。整套约需 3～5 分钟，建议 Docker Desktop 至少分配 8GB 内存；与 OpenMetadata 实验包同时运行时容易内存不足，建议先 `docker compose stop`。

常用命令：

```bash
./scripts/dh.sh api GET /health
./scripts/dh.sh api GET /config
./scripts/dh.sh search equipment
./scripts/dh.sh lineage 'urn:li:dataset:(urn:li:dataPlatform:postgres,equipment_platform.public.equipment,PROD)'
./scripts/dh.sh clean
```

## 4. 实验清单（按顺序做）

| 实验 | 主题 | 关键收获 |
| --- | --- | --- |
| [01](labs/01-start-and-datasets.md) | 启动与数据集建模 | Entity / URN / Aspect / MCP |
| [02](labs/02-lineage.md) | 表级与列级血缘 | upstreamLineage、fineGrainedLineages |
| [03](labs/03-tags-glossary-domain.md) | 标签、术语与域 | 治理元数据如何挂到实体 |
| [04](labs/04-search-and-impact.md) | 搜索与影响分析 | 搜索 API、下游血缘、索引重建 |

每个实验固定写法：目标 → 命令 → **预期现象** → 破坏性实验 → 自检问题。

## 5. 排障清单

| 现象 | 优先检查 |
| --- | --- |
| 拉镜像失败 | 使用代理：`HTTPS_PROXY=http://127.0.0.1:7890 docker compose up -d` |
| `system-update` 反复失败 | `docker compose logs system-update`；确认 MySQL / Kafka / OpenSearch 都 health |
| GMS 启动后立刻退出 | 多半是 `system-update` 未成功完成，先看它的日志 |
| 写入返回 200 但查不到 | 变更经 Kafka 异步处理，等 3～10 秒；血缘图与搜索可能更久 |
| 血缘查询 `total: 0` | 图索引异步构建，等十几秒；确认 `upstreamLineage` aspect 已写入 |
| 中文搜索无结果 | DataHub 默认英文分词，中文需自定义 analyzer；本实验用英文表名检索 |
| 直接 POST `globaltags` 后标签消失 | 治理 aspect 要用 `addTag`/`addTerm`/`setDomain` mutation，不要直写 |
| 重复执行 `ingest` | OpenAPI 的 POST 是 CREATE 语义，已存在的 aspect 会显示 `skipped (already exists)`，属正常；要覆盖内容需先 DELETE 对应 aspect |
| URN 校验失败 | 括号、逗号、平台名大小写必须精确；schemaField URN 要嵌套完整 dataset URN |
| 内存不足 / 容器被 kill | 停掉 OpenMetadata；或调低 `JAVA_OPTS` / `OPENSEARCH_JAVA_OPTS` |
| `curl` 返回空 | 系统代理拦截 localhost：用 `./scripts/dh.sh`（已 `--noproxy '*'`） |
| 想彻底重来 | `./scripts/dh.sh clean` 会删除所有数据卷 |

## 6. 与平台其他组件的关系

- 与 OpenMetadata 二选一：两者都是目录层，DataHub 强在血缘图谱与事件驱动模型，OpenMetadata 强在一体化治理与 UI；
- 与 OpenLineage：DataHub 提供 ingestion 框架消费 OpenLineage 风格事件，但需要额外部署 ingestion 与 Airflow，本实验不包含；
- 与权限：DataHub 自己有一套基于 Policy 的元数据权限，但**不替代** OpenFGA/OPA 对业务数据的访问控制。

## 7. 完成标准

能不看文档回答：

- Entity、Aspect、MCP 三者关系？
- 为什么写入 MCP 后不能立刻搜到？
- 表级血缘和 `fineGrainedLineages` 分别描述什么？
- 标签与域分别解决什么问题？
- 为什么 DataHub 不能替代 OpenFGA 做授权？

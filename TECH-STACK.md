# 企业本体平台推荐技术栈

> 约束：**完全开源 + 商业友好**。只选 OSI 认可、可自托管、不依赖 open-core 付费能力的组件。
> 适用范围：`docs/技术验证分阶段目标.md` 中的企业本体平台 PoC 与后续自建生产环境。
> 最后更新：2026-12-01

## 1. 选型标准

### 许可证白名单

- Apache-2.0
- MIT
- BSD-2-Clause / BSD-3-Clause
- MPL-2.0（弱 copyleft，不修改 MPL 文件时可商用）
- PostgreSQL License

### 明确排除

- AGPL-3.0：SaaS 场景下网络使用也可能触发源码开放义务
- SSPL：MongoDB、旧版 Redis 等
- BSL 1.1：Vault、Terraform 等
- Elastic License 2.0：Elasticsearch、Kibana
- Confluent Community License：部分 Schema Registry / ksqlDB 发行版

### 其他原则

- 核心能力不能依赖付费版；open-core 只使用其开源核心
- 优先 arm64 镜像，能在 macOS + Docker Compose 单机跑通
- 许可证按版本复核，不以“社区版”口头描述为准
- 传递依赖也要扫描，尤其是 JDBC 驱动、插件、前端 npm 包

## 2. 推荐栈总表

### 2.1 核心必选

| 层 | 推荐组件 | 许可证 | 在平台中的职责 | 当前状态 |
| --- | --- | --- | --- | --- |
| 业务库 / 元数据库 | PostgreSQL | PostgreSQL License | 业务原始数据、对象编辑账本、Schema 元数据 | 已有 |
| 对象存储 | RustFS | Apache-2.0 | 保存 Parquet 等 Iceberg 数据文件 | 已有 |
| 表格式 | Apache Iceberg | Apache-2.0 | 表、Snapshot、Manifest、Schema Evolution | 已有 |
| 消息总线 | Apache Kafka | Apache-2.0 | 实时事件传输、削峰解耦 | 已有 |
| 数据集成 | Apache SeaTunnel | Apache-2.0 | Source → Transform → Sink 的数据搬运 | 已有 |
| 流计算 | Apache Flink | Apache-2.0 | 清洗、转换、聚合、事件时间处理 | 已有 |
| OLAP | StarRocks | Apache-2.0 | 外部 Catalog 查询、JOIN、聚合 | 已有 |
| 搜索 | OpenSearch | Apache-2.0 | 全文检索、字段过滤、索引服务 | 已有 |
| 身份认证 | Keycloak | Apache-2.0 | OIDC/SAML、SSO、MFA、用户/组/角色 | 已有实验包 |
| 对象级授权 | OpenFGA | Apache-2.0 | 关系型授权（ReBAC）：Project/Dataset/字段继承 | 已有 |
| 血缘契约 | OpenLineage | Apache-2.0 | 标准化 RunEvent 与 facets | 已有 |
| 本体运行时 | Go + PostgreSQL | Go BSD-3 / PostgreSQL License | Object/Query/Action/Permission 执行点 | 自研核心 |

### 2.2 按需补充

| 层 | 推荐组件 | 许可证 | 何时引入 |
| --- | --- | --- | --- |
| 行列策略 | OPA | Apache-2.0 | 需要行过滤、列掩码、跨系统统一策略 |
| 数据湖策略 | Apache Ranger | Apache-2.0 | Hive/Spark/HDFS/Kafka 生态的列掩码、行过滤、审计 |
| 血缘/目录（小规模） | Marquez | Apache-2.0 | PoC、单团队、血缘查询为主 |
| 血缘/目录（生产） | DataHub 或 OpenMetadata | Apache-2.0 | 多团队、需要目录、搜索、标签、影响分析 |
| 批/交互查询 | Apache Spark / Trino | Apache-2.0 | 需要更大规模批处理或联邦查询 |
| 调度 | Apache Airflow / Dagster | Apache-2.0 | 任务依赖、回填、定时调度 |
| 数据质量 | Great Expectations / Soda Core | Apache-2.0 | 关键表的数据质量断言 |
| Schema Registry | Apicurio Registry / Karapace | Apache-2.0 | Kafka 消息 Schema 管理 |
| BI | Apache Superset | Apache-2.0 | 自助分析、看板 |
| 可视化 | OpenSearch Dashboards / Perses | Apache-2.0 | 日志、指标、搜索可视化 |
| 密钥管理 | OpenBao | MPL-2.0 | 生产密钥、证书、动态凭据 |
| 基础设施即代码 | OpenTofu | MPL-2.0 | 多环境基础设施编排 |
| 缓存 | Valkey | BSD-3-Clause | 会话、热点数据缓存 |
| 监控 | Prometheus + Perses | Apache-2.0 | 指标采集与看板 |

> MPL-2.0 属于弱 copyleft：不修改 MPL 文件时可用于商业闭源产品；如果法务要求“纯宽松许可证”，可暂不引入 OpenBao/OpenTofu。

## 3. 参考架构

```text
数据面
  PostgreSQL / CSV / IoT
        │
        ▼
  SeaTunnel ──► Kafka ──► Flink ──► Iceberg ──► RustFS
                                      │
                                      ├──► StarRocks（分析）
                                      └──► OpenSearch（搜索）
                                              │
                                              ▼
                                   Go Ontology Runtime
                                   Object / Query / Action
                                              │
                                              ▼
                                        Agent / BI / API

控制面
  Keycloak（认证，签发 token）
        │
        ├──► OpenFGA（对象级/关系型判定）
        └──► OPA / Ranger（行/列/动作策略）
                    ▲
                    │ 写 tuple / 策略 / 标签
              Policy Sync
                    ▲
                    │ 读血缘 / 标签
  Flink / SeaTunnel / StarRocks ──► OpenLineage ──► Marquez / DataHub / OpenMetadata
```

### 关键边界

- **Keycloak 只认证**：回答“你是谁”，签发 access/ID/refresh token，不判断业务数据权限。
- **OpenFGA 管对象关系**：回答“这个用户/组对 Project、Dataset、字段有没有某种关系”，不做行过滤。
- **OPA / Ranger 管行/列/动作**：回答“进去后能看哪些行、哪些列、能否写”，由查询引擎或 Go Runtime 执行。
- **查询引擎 / 本体 Runtime 是 PEP**：真正裁剪行、列、拒绝请求；授权引擎只给判定。
- **OpenLineage / Catalog 只记录事实**：不参与在线判定；血缘通过 Policy Sync 异步转成 tuple、策略或标签。

## 4. 身份、授权与策略传播

### 4.1 在线链路

```text
用户 → Keycloak 登录 → token
     → BI / Agent / API
     → Go Runtime / StarRocks / Trino（PEP）
     → OpenFGA（对象级 Check/ListObjects）
     → OPA / Ranger（行列策略）
     → 返回裁剪后的数据
```

### 4.2 离线链路

```text
Flink / SeaTunnel / StarRocks
  → OpenLineage 事件（inputs、outputs、columnLineage）
  → Marquez / DataHub / OpenMetadata
  → Policy Sync（读血缘、标签、分类）
  → 写 OpenFGA tuple / OPA 策略 / Catalog 标签
```

### 4.3 传播原则

- **传播分类，不传播 ACL**：把 `PII` 等标签沿血缘传到下游，而不是把“谁能看”复制到下游。
- **强制控制优先**：需要跨 ETL、导出、Agent 输出继续生效的，用 Marking/Classification 类机制；只控制读取的，用行/列策略。
- **血缘不进热路径**：在线查询只读 OpenFGA/OPA 的判定结果，不实时遍历血缘。
- **最小覆盖**：表级血缘全覆盖，列级只覆盖 PII、财务、核心报表等关键链路。

## 5. 与分阶段目标的对应

| 阶段 | 目标 | 主要组件 | 治理/安全补充 |
| --- | --- | --- | --- |
| 0 | 基础环境 | Docker、PostgreSQL、Python | 无 |
| 1 | 存储/查询/传输 | RustFS、PostgreSQL、Kafka | 无 |
| 2 | 数据采集 | SeaTunnel、Kafka | 无 |
| 3 | 实时湖仓 | Flink、Iceberg、RustFS | OpenLineage 埋点 |
| 4 | 分析查询 | StarRocks | 行/列策略预留 |
| 5 | 搜索 | OpenSearch | 索引权限与数据源分离 |
| 6 | 本体运行时 | Go Runtime、PostgreSQL | Keycloak token、OpenFGA 对象权限 |
| 7 | 权限与血缘 | Keycloak、OpenFGA、OpenLineage/Marquez | OPA/Ranger 行列策略、Policy Sync |
| 8 | Action 闭环 | Go Runtime、PostgreSQL、Kafka | Action 级授权、审计 |
| 9 | Agent 集成 | Ontology Tools、Agent | 工具级权限、审计与可回放轨迹 |

## 6. 三档落地组合

### A. 最小 PoC（当前阶段）

```text
PostgreSQL + RustFS + Iceberg + Kafka + SeaTunnel + Flink + StarRocks + OpenSearch
OpenLineage + Marquez
Keycloak + OpenFGA
Go Ontology Runtime
```

目标：跑通数据流、本体查询、最小权限闭环。不要提前引入 DataHub、OPA、Ranger、Superset。

### B. 团队生产

```text
血缘/目录：OpenLineage + DataHub 或 OpenMetadata
身份：Keycloak
对象授权：OpenFGA
行列策略：OPA 或 Ranger
计算：Flink + StarRocks/Trino
存储：Iceberg on RustFS/S3
消息：Kafka
集成：SeaTunnel + Debezium/Flink CDC
Schema：Apicurio/Karapace
BI：Superset
监控：Prometheus + Perses
```

重点补：目录与搜索、行列策略、策略同步、审计、契约测试。

### C. 强合规 / 大规模（仍坚持全开源）

```text
在 B 的基础上增加：
- Ranger（数据湖细粒度策略与审计）
- OpenBao（密钥/证书）
- OpenTofu（环境编排）
- 数据质量：Great Expectations / Soda Core
- 策略即代码：OPA + CI 校验
```

如果接受商业/云原生，才考虑 Unity Catalog、Snowflake Horizon、Lake Formation、Immuta、Privacera；在“完全开源”约束下不选。

## 7. 明确避免

| 组件 | 问题 | 替代 |
| --- | --- | --- |
| Elasticsearch / Kibana | SSPL / Elastic License 2.0 | OpenSearch + OpenSearch Dashboards |
| Redis | SSPL / RSAL，新版本 AGPL | Valkey（BSD-3） |
| MongoDB | SSPL | PostgreSQL |
| MinIO | AGPL-3.0 | RustFS / SeaweedFS（Apache-2.0） |
| Grafana | AGPL-3.0 | Superset / OpenSearch Dashboards / Perses |
| Vault | BSL 1.1 | OpenBao（MPL-2.0） |
| Terraform | BSL 1.1 | OpenTofu（MPL-2.0） |
| Confluent Schema Registry / ksqlDB | Confluent Community License | Apicurio / Karapace / Flink SQL |
| Neo4j | GPLv3 + 商业版 | PostgreSQL 递归查询 / JanusGraph（Apache-2.0） |
| Metabase | AGPL-3.0 | Superset（Apache-2.0） |

> open-core 组件（DataHub、OpenMetadata、dbt、Airflow 等）核心是 Apache-2.0，但企业功能/云服务收费。只使用开源核心即可满足本项目的商业友好要求。

## 8. 许可证合规动作

1. **锁版本**：许可证会随版本变化，不要使用 `latest`。
2. **扫描许可证**：CI 中执行 `trivy fs --scanners license .`，或使用 FOSSA / ScanCode。
3. **保留 NOTICE**：Apache-2.0 要求保留版权、NOTICE、变更声明。
4. **检查传递依赖**：JDBC 驱动、Python 包、npm 包、Grafana/BI 插件。
5. **区分 MPL**：MPL-2.0 允许商用，但修改过的 MPL 文件需要开源；法务要求宽松许可证时排除。
6. **禁止 AGPL 网络使用**：SaaS 场景尤其注意。

## 9. 选型原则与反模式

- **不要用 OpenFGA 做行级过滤**：它不知道行里的值，硬做会导致 tuple 爆炸。
- **不要用 OPA 遍历深关系图**：关系问题交给 OpenFGA。
- **不要复制 ACL 到下游**：传播标签/分类，让下游按策略处理。
- **不要把血缘放进查询热路径**：离线同步 tuple/策略，在线只读结果。
- **不要一开始全量部署**：按分阶段目标逐层验证，避免“容器全绿但说不清数据怎么流”。
- **不要自研治理基础设施**：本体 Runtime 是项目核心，可以自研；血缘存储、授权引擎、身份认证优先用成熟开源组件。

## 10. 相关文档

- [技术验证分阶段目标](docs/技术验证分阶段目标.md)
- [Marquez 组件](components/marquez/README.md)
- [OpenFGA 组件](components/openfga/README.md)
- [Keycloak 组件](components/keycloak/README.md)
- [OpenSearch 组件](components/opensearch/README.md)
- 其他组件：`components/` 下各目录的 README

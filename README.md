# 基于 Hadoop 生态的日志数据离线统计与存储实践

> 《大数据开发技术Ⅰ》课程设计 · 项目一 · 小组完整工程
> 技术栈：Hadoop 3.x · MapReduce · Hive · HBase · YARN · Java 8 · Maven

以 10 万行 Web 访问日志为数据源，完整走通 **HDFS → MapReduce → Hive → HBase → YARN** 的离线数据处理链路，实现日志清洗、状态码统计、关键词词频统计、多维聚合分析与结果持久化查询，各阶段结果相互印证、完全一致。

---

## 一、系统架构

```
原始日志(10万行)  ──gen_logs.py──▶  data/access.log
                                        │  hdfs_upload.sh（按日期一级分区）
                                        ▼
   ┌────────────────────────  HDFS  /input/logs/2026-12-01/access.log  ────────────────────────┐
   │                                    │  run_mr.sh（YARN 统一调度）                              │
   │                     ┌──────────────┼──────────────┐                                         │
   │                     ▼              ▼              ▼                                         │
   │              LogCleanJob    StatusCountJob  KeywordCountJob  （清洗 / 状态码 / 关键词）        │
   │                     └──────────────┼──────────────┘                                         │
   │                                    ▼  /tmp/logproject/output/                                │
   │              ┌─────────────────────┴─────────────────────┐                                  │
   │              ▼                                           ▼                                  │
   │     Hive 外部表 + 3 组聚合                        HBaseWriter(Java API) → log_stats 表         │
   │   （状态码 / 关键词 / 日期）                    （RowKey=维度_维度值_日期，get/Scan/Filter）     │
   └──────────────────────────────────────────────────────────────────────────────────────────────┘
```

各层职责：HDFS 可靠存储与分区管理；MapReduce 并行清洗与计数；Hive 类 SQL 多维聚合；HBase 结果存储与按维度快速查询；YARN 负责全部作业的资源调度。

---

## 二、核心统计结果（真实运行）

| 指标 | 结果 | 数据来源 |
|---|---|---|
| 原始日志总量 | 100000 行 | `data/access.log`（约 6.5 MB，2 副本） |
| 状态码统计 | 200=69945、302=8063、404=8009、201=5055、301=4956、500=3972，合计 **100000** | MapReduce / Hive |
| 关键词词频 | 12 个技术关键词，合计 **100000** | MapReduce / Hive |
| 按日期 PV | 20100 + 20060 + 19970 + 19873 + 19997 = **100000** | Hive |
| HBase 结果表 | `log_stats`，18 行（6 状态码 + 12 关键词），`get status_200_2026-12-01` = **69945** | HBase |

> MapReduce、Hive、HBase 三条独立路线结果完全吻合，相互印证了统计的正确性。

---

## 三、运行截图

<details>
<summary>点击展开全部 12 张现场运行截图</summary>

| 步骤 | 命令 | 截图 |
|---|---|---|
| 集群进程 | `jps` | ![集群进程](docs/screenshots/01_集群进程jps.jpg) |
| HDFS 分区目录 | `hdfs dfs -ls -R /input/logs` | ![分区目录](docs/screenshots/02_HDFS分区目录.jpg) |
| HDFS 文件大小 | `hdfs dfs -du -h /input/logs/2026-12-01/access.log` | ![文件大小](docs/screenshots/03_HDFS文件大小.jpg) |
| 副本数与块信息 | `hdfs fsck /input/logs/2026-12-01/access.log -files -blocks -locations` | ![副本数](docs/screenshots/04_HDFS副本数fsck.jpg) |
| MR 状态码统计 | `hdfs dfs -cat /tmp/logproject/output/status/part-r-00000` | ![状态码](docs/screenshots/06_MR状态码统计.jpg) |
| MR 关键词统计 | `hdfs dfs -cat /tmp/logproject/output/keyword/part-r-00000` | ![关键词](docs/screenshots/07_MR关键词统计.jpg) |
| YARN 作业列表 | `yarn application -list -appStates ALL` | ![YARN](docs/screenshots/08_YARN作业列表.jpg) |
| HBase get 查询 | `get 'log_stats', 'status_200_2026-12-01'` | ![get](docs/screenshots/09_HBase_get查询.jpg) |
| HBase 前缀扫描 | `scan 'log_stats', {FILTER => "PrefixFilter('status_')", LIMIT => 20}` | ![scan](docs/screenshots/10_HBase_scan前缀.jpg) |
| HBase 行数统计 | `count 'log_stats'` | ![count](docs/screenshots/11_HBase_count行数.jpg) |
| Hive 聚合结果 | `/opt/hive/bin/hive -f scripts/hive_analysis.hql` | ![Hive](docs/screenshots/12_Hive聚合结果.jpg) |

</details>

---

## 四、目录结构

```
log-analysis-project/
├── pom.xml                          # Maven 配置（Hadoop 3.3.6 / HBase 2.5.6 / JDK 1.8）
├── README.md                        # 本说明（仓库主页）
├── .gitignore
├── data/
│   ├── access.log                   # 10 万行原始日志（由 gen_logs.py 生成）
│   └── sample/access_sample.log     # 小规模样例
├── docs/screenshots/                # 12 张现场运行成功截图
├── scripts/
│   ├── gen_logs.py                  # 生成 10 万行日志
│   ├── hdfs_upload.sh               # 上传并按日期分区到 /input/logs
│   ├── run_mr.sh                    # 提交 3 个 MapReduce 作业（hadoop jar）
│   ├── hive_analysis.hql            # Hive 外部表 + 3 组聚合查询
│   ├── hbase_init.sh                # 建 HBase 结果表 log_stats
│   ├── hbase_query.sh               # get / Scan / PrefixFilter / ValueFilter / count
│   ├── deploy_4g.sh                 # 4GB 内存一键优化部署
│   └── fix_hive_final.sh            # Hive log4j2 冲突一键修复
└── src/main/java/com/coursedesign/loganalysis/
    ├── LogParser.java               # 日志解析与脏数据过滤（状态码正则 ^[1-5]\d{2}$）
    ├── LogCleanJob.java             # MR1：日志清洗
    ├── StatusCountJob.java          # MR2：状态码统计
    ├── KeywordCountJob.java         # MR3：关键词词频统计
    └── HBaseWriter.java             # Java API 写入 HBase
```

---

## 五、一键复现

```bash
# 0. 准备环境（展示前一天执行一次）
bash scripts/deploy_4g.sh     # 限内存、起集群、建表写入
bash scripts/fix_hive_final.sh # 修复 Hive log4j2 配置冲突

# 1. 编译打包
cd /root/log-analysis-project && mvn clean package -DskipTests

# 2. 启动集群并上传日志（按日期分区）
start-all.sh
bash scripts/hdfs_upload.sh

# 3. 运行 MapReduce（提交到 YARN）
bash scripts/run_mr.sh

# 4. Hive 聚合查询
/opt/hive/bin/hive -f scripts/hive_analysis.hql

# 5. HBase 建表 / 写入 / 查询
bash scripts/hbase_init.sh
bash scripts/hbase_query.sh
```

查看关键结果：

```bash
hdfs dfs -cat /tmp/logproject/output/status/part-r-00000
hdfs dfs -cat /tmp/logproject/output/keyword/part-r-00000
yarn application -list -appStates ALL
hbase shell -e "get 'log_stats', 'status_200_2026-12-01'; count 'log_stats'"
```

---

## 六、运行环境

| 组件 | 版本 / 说明 |
|---|---|
| 操作系统 | CentOS 7（64 位，主节点 4GB 内存） |
| JDK | 1.8 |
| Hadoop | 3.3.6（HDFS / YARN / MapReduce，副本数 2） |
| Hive | 3.1.3（外部表 + 聚合查询） |
| HBase | 2.5.6（自带 ZooKeeper，伪分布式） |
| 构建工具 | Maven 3.x |
| 运行模式 | 单节点伪分布式（按可扩展分布式架构设计，生产环境可横向扩容） |

---

## 七、小组分工

| 模块 | 职责 |
|---|---|
| 数据层 | 日志生成脚本、HDFS 分区上传与副本策略 |
| 计算层 | MapReduce 清洗 / 状态码 / 关键词三个作业、YARN 提交 |
| 分析层 | Hive 外部表与多维聚合查询 |
| 存储层 | HBase 表与 RowKey 设计、Java API 写入、查询脚本 |
| 文档与答辩 | 汇总报告、现场演示清单、代码与截图、答辩讲解 |

> 详细分工、答辩话术与现场 6 分钟演示流程见交付文档《项目一分工与答辩话术.docx》《现场展示操作清单.docx》。

-- ============================================================
-- 项目一：Hive 外部表与聚合统计脚本
-- 功能：映射 HDFS 清洗后日志，完成按日期/状态码/关键词的聚合查询
-- 运行：hive -f scripts/hive_analysis.hql
-- ============================================================

-- 若重复执行，先删除旧表（按需取消注释）
-- DROP TABLE IF EXISTS log_raw;
-- DROP TABLE IF EXISTS log_status_stat;
-- DROP TABLE IF EXISTS log_keyword_stat;
-- DROP TABLE IF EXISTS log_date_stat;

-- ------------------------------------------------------------
-- 1. 建立外部表 log_raw，映射 HDFS 上 MapReduce 清洗后的日志
--    清洗后日志格式：时间 状态码 请求路径 关键词 客户端IP 响应字节数
--    用空格分隔，COLLECTION ITEMS TERMINATED BY ' ' 按空格切分字段
-- ------------------------------------------------------------
CREATE EXTERNAL TABLE IF NOT EXISTS log_raw (
    log_time    STRING,
    status      STRING,
    request_url STRING,
    keyword     STRING,
    client_ip   STRING,
    bytes       BIGINT
)
ROW FORMAT DELIMITED
FIELDS TERMINATED BY ' '
STORED AS TEXTFILE
LOCATION '/tmp/logproject/output/clean';

-- 验证外部表映射是否成功（应能看到清洗后的日志）
SELECT * FROM log_raw LIMIT 10;

-- ------------------------------------------------------------
-- 建内部表存放聚合结果，便于后续核对与导出
-- ------------------------------------------------------------
CREATE TABLE IF NOT EXISTS log_status_stat (
    status STRING,
    pv     BIGINT
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE;

CREATE TABLE IF NOT EXISTS log_keyword_stat (
    keyword STRING,
    cnt     BIGINT
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE;

CREATE TABLE IF NOT EXISTS log_date_stat (
    log_date  STRING,
    daily_pv  BIGINT,
    avg_bytes DOUBLE
)
ROW FORMAT DELIMITED FIELDS TERMINATED BY '\t'
STORED AS TEXTFILE;

-- ============================================================
-- 2. 聚合查询一：按状态码统计访问次数（对应 MR 状态码统计）
-- ============================================================
INSERT OVERWRITE TABLE log_status_stat
SELECT
    status,
    COUNT(*) AS pv
FROM log_raw
GROUP BY status
ORDER BY pv DESC;

-- 直接查看状态码统计结果
SELECT status, COUNT(*) AS pv
FROM log_raw
GROUP BY status
ORDER BY pv DESC;

-- ============================================================
-- 3. 聚合查询二：按关键词统计词频（对应 MR 关键词词频统计）
-- ============================================================
INSERT OVERWRITE TABLE log_keyword_stat
SELECT
    keyword,
    COUNT(*) AS cnt
FROM log_raw
GROUP BY keyword
ORDER BY cnt DESC;

-- 直接查看关键词词频结果
SELECT keyword, COUNT(*) AS cnt
FROM log_raw
GROUP BY keyword
ORDER BY cnt DESC;

-- ============================================================
-- 4. 聚合查询三：按日期统计每日访问量与平均响应字节数
--    substr(log_time,1,10) 截取日期，实现按天聚合
-- ============================================================
INSERT OVERWRITE TABLE log_date_stat
SELECT
    substr(log_time, 1, 10) AS log_date,
    COUNT(*) AS daily_pv,
    ROUND(AVG(bytes), 2) AS avg_bytes
FROM log_raw
GROUP BY substr(log_time, 1, 10)
ORDER BY log_date;

-- 直接查看按日期统计结果
SELECT substr(log_time, 1, 10) AS log_date,
       COUNT(*) AS daily_pv,
       ROUND(AVG(bytes), 2) AS avg_bytes
FROM log_raw
GROUP BY substr(log_time, 1, 10)
ORDER BY log_date;

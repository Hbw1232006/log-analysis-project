#!/bin/bash
# ============================================================
# 项目一：MapReduce 作业提交运行脚本（提交到 YARN）
# 依次运行：日志清洗 → 状态码统计 → 关键词词频统计
# 运行：bash scripts/run_mr.sh
# ============================================================

# 统一路径：原始日志按官方要求存 /input/logs/日期/，输出结果存 /tmp/logproject/output/
# 与 hdfs_upload.sh、hive_analysis.hql、hbase_init.sh 完全一致
JAR=target/log-analysis-1.0.jar
INPUT=/input/logs/2026-12-01/access.log
OUT_BASE=/tmp/logproject/output
CLEAN=$OUT_BASE/clean
STATUS=$OUT_BASE/status
KEYWORD=$OUT_BASE/keyword

# 删除旧输出目录（HDFS 上输出目录必须不存在）
echo "===== 0. 清理旧输出目录 ====="
hdfs dfs -rm -r -f $CLEAN $STATUS $KEYWORD

# 说明：mapreduce.framework.name=yarn 时 hadoop jar 同样提交到 YARN，
# 且只有 hadoop jar 支持"jar 包名 主类名 参数"的写法（yarn jar 会把主类名当输入路径）
echo "===== 1. MapReduce 日志清洗作业（提交 YARN） ====="
hadoop jar $JAR com.coursedesign.loganalysis.LogCleanJob $INPUT $CLEAN

echo "===== 2. MapReduce 状态码统计作业（提交 YARN） ====="
hadoop jar $JAR com.coursedesign.loganalysis.StatusCountJob $CLEAN $STATUS

echo "===== 3. MapReduce 关键词词频统计作业（提交 YARN） ====="
hadoop jar $JAR com.coursedesign.loganalysis.KeywordCountJob $CLEAN $KEYWORD

echo "===== 4. 查看统计结果 ====="
echo "--- 状态码统计结果 ---"
hdfs dfs -cat $STATUS/part-r-00000
echo "--- 关键词词频统计结果 ---"
hdfs dfs -cat $KEYWORD/part-r-00000

echo "===== 5. YARN 作业记录（含已完成的作业，截图用） ====="
yarn application -list -appStates ALL

echo "===== MapReduce 作业全部完成 ====="

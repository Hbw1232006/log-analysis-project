#!/bin/bash
# ============================================================
# 项目一：HBase 结果表建表 + 写入脚本（已修复）
# 修复点：
#   1) 先把 HDFS 统计结果 get 到本地，再交给 HBaseWriter（原版直接传 HDFS 路径会读不到）
#   2) 用 hbase classpath 补充 HBase 依赖（provided  scope 的 jar 里不含 HBase 类）
# 运行：bash scripts/hbase_init.sh
# 重复执行前请先手动删除旧表：hbase shell 中执行 disable 'log_stats'; drop 'log_stats'
# ============================================================

echo "===== 1. 创建 HBase 结果表 log_stats ====="
hbase shell <<'EOF'
create 'log_stats', {NAME => 'info', VERSIONS => 1}
describe 'log_stats'
list
EOF

echo "===== 2. 把 MR 统计结果从 HDFS 拉到本地 ====="
hdfs dfs -get -f /tmp/logproject/output/status/part-r-00000 ./status_result.txt
hdfs dfs -get -f /tmp/logproject/output/keyword/part-r-00000 ./keyword_result.txt

echo "===== 3. 加载 HBase 依赖（关键，否则报 ClassNotFound）====="
export HADOOP_CLASSPATH=$(hbase classpath)

echo "===== 4. 写入 HBase ====="
hadoop jar target/log-analysis-1.0.jar \
  com.coursedesign.loganalysis.HBaseWriter status ./status_result.txt
hadoop jar target/log-analysis-1.0.jar \
  com.coursedesign.loganalysis.HBaseWriter keyword ./keyword_result.txt

echo "===== 建表与写入完成 ====="

#!/bin/bash
# ============================================================
# 项目一：4GB 环境 HBase meta 表重建 + 建表写入查询（一键）
# 场景：进程都在、ZK 2181 连得上，但 hbase:meta 未上线，
#       报 "No meta znode available" / "Table 'hbase:meta' not online"
# 原理：彻底杀干净 HBase 三进程 -> 清 HDFS /hbase 与本地 ZK ->
#       重启让 HMaster 从空集群重建 meta -> 正确等待 meta 上线
#       -> 建表 -> Java API 写入 -> get/Scan/Filter 查询验证
# 不重启 Hadoop（Hadoop 正常），只重置 HBase，速度快
# 用法：bash fix_meta_4g.sh
# ============================================================

export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin:/usr/local/hadoop/bin:/usr/local/hadoop/sbin
source /etc/profile.d/bigdata_env.sh 2>/dev/null
export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin

PROJ=/root/log-analysis-project
echo "########## HBase meta 重建开始 ##########"

# ---------- 1. 彻底杀干净 HBase 三进程 ----------
echo "===== 1. 彻底停止 HBase 进程 ====="
for round in 1 2; do
  for p in HMaster HRegionServer HQuorumPeer; do
    pids=$(jps | grep -w "$p" | awk '{print $1}')
    if [ -n "$pids" ]; then
      echo "  第$round轮 杀掉 $p : $pids"
      kill -9 $pids 2>/dev/null || true
    fi
  done
  sleep 4
done
echo "--- 残留（应为空）---"
jps | grep -E "HMaster|HRegionServer|HQuorumPeer" || echo "  已全部停止"

# ---------- 2. 清空 HDFS /hbase 与本地 ZK ----------
echo ""
echo "===== 2. 清空损坏的 HBase 状态 ====="
hdfs dfs -rm -r -f /hbase >/dev/null 2>&1 || true
rm -rf /opt/hbase/zkdata/*
echo "  已清空 HDFS /hbase 与 /opt/hbase/zkdata/"

# ---------- 3. 确认内存配置仍是 4GB 优化版 ----------
echo ""
echo "===== 3. 内存配置（4GB 优化版）====="
grep -E "HBASE_HEAPSIZE|HBASE_MASTER_OPTS|HBASE_REGIONSERVER_OPTS|HBASE_MANAGES_ZK" /opt/hbase/conf/hbase-env.sh | tail -4

# ---------- 4. 启动 HBase ----------
echo ""
echo "===== 4. 启动 HBase ====="
start-hbase.sh
echo "  已发出启动命令"

# ---------- 5. 正确等待 meta 上线 ----------
# 一次 shell 会话同时执行 status + list，避免每条冷启动；
# 判据：有 "live servers" 且不含 "No meta znode" / "not online" / "RetriesExhausted"
echo ""
echo "===== 5. 等待 hbase:meta 上线（最多约 4 分钟）====="
READY=0
for i in $(seq 1 10); do
  OUT=$(timeout 45 bash -c "printf 'status\nlist\nexit\n' | hbase shell -n" 2>/dev/null | grep -v "SLF4J\|log4j")
  LIVE=$(echo "$OUT" | grep -i "live servers" | head -1)
  BAD=$(echo "$OUT" | grep -iE "No meta znode|not online|RetriesExhausted|ERROR" | head -1)
  if [ -n "$LIVE" ] && [ -z "$BAD" ]; then
    echo ">>> meta 已上线！$LIVE"
    READY=1
    break
  fi
  echo "  等待中 ($i/10) | live:[$LIVE] | 状态:$([ -n "$BAD" ] && echo "$BAD" | cut -c1-90 || echo 'meta 初始化中')"
  sleep 8
done

echo ""
echo "--- 当前进程 ---"
jps | grep -E "NameNode|DataNode|ResourceManager|NodeManager|HMaster|HRegionServer|HQuorumPeer"

if [ "$READY" -ne 1 ]; then
  echo ""
  echo "【失败】meta 仍未上线，master 日志末尾："
  tail -30 /opt/hbase/logs/*master*.log 2>/dev/null
  echo "请把本脚本输出 + 日志发我。"
  echo "########## 重建结束（未就绪）##########"
  exit 1
fi

# ---------- 6. 建表 ----------
echo ""
echo "===== 6. 创建结果表 log_stats ====="
echo "create 'log_stats', {NAME => 'info', VERSIONS => 1}" | hbase shell -n 2>/dev/null | grep -v "SLF4J\|log4j"

# ---------- 7. 拉 MR 结果 ----------
echo ""
echo "===== 7. 从 HDFS 拉取 MR 统计结果 ====="
cd "$PROJ"
hdfs dfs -get -f /tmp/logproject/output/status/part-r-00000 ./status_result.txt
hdfs dfs -get -f /tmp/logproject/output/keyword/part-r-00000 ./keyword_result.txt
wc -l ./status_result.txt ./keyword_result.txt

# ---------- 8. Java API 写入 ----------
echo ""
echo "===== 8. Java API 写入 HBase ====="
export HADOOP_CLASSPATH=$(hbase classpath)
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter status ./status_result.txt
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter keyword ./keyword_result.txt

# ---------- 9. 一次进入 shell 完成全部查询验证 ----------
echo ""
echo "===== 9. 查询验证 ====="
hbase shell -n 2>/dev/null <<'EOF' | grep -v "SLF4J\|log4j\|^$"
get 'log_stats', 'status_200_2026-12-01'
get 'log_stats', 'keyword_hadoop_2026-12-01'
scan 'log_stats', {FILTER => "PrefixFilter('status_')", LIMIT => 20}
count 'log_stats'
EOF

echo ""
echo "########## 重建完成，HBase 已可现场真实演示！##########"

#!/bin/bash
# ============================================================
# HBase 一键修复脚本（完全自包含，拖到任意目录都能跑）
# 解决：No meta znode available / Server is not running yet
# 原理：强制杀掉 HBase 进程，清空 ZooKeeper 残留索引，让 HMaster 重建 meta 表
# 数据存在 HDFS 的 /hbase 上，不会丢失
# 用法：把本文件拖进虚拟机后执行  bash fix_hbase.sh
# ============================================================

export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin:/usr/local/hadoop/bin:/usr/local/hadoop/sbin

echo "########## HBase 一键修复开始 ##########"

echo "===== 1. 强制停止 HBase 进程（不用 stop-hbase.sh，避免无限等待）====="
for p in HRegionServer HMaster HQuorumPeer; do
  pids=$(jps | grep -w "$p" | awk '{print $1}')
  if [ -n "$pids" ]; then
    echo "  杀掉 $p : $pids"
    kill -9 $pids 2>/dev/null || true
  fi
done
sleep 8
echo "--- 残留进程（应为空）---"
jps | grep -E "HMaster|HRegionServer|HQuorumPeer" || echo "  已全部停止"

echo "===== 2. 清空 ZooKeeper 残留索引 ====="
rm -rf /opt/hbase/zkdata/*
echo "  已清空 /opt/hbase/zkdata/"

echo "===== 3. 重新启动 HBase ====="
start-hbase.sh
echo "  已发出启动命令"

echo "===== 4. 等待 HMaster 就绪（最多约 3 分钟）====="
READY=0
for i in $(seq 1 30); do
  if echo "list" | hbase shell -n 2>/dev/null | grep -q "log_stats"; then
    echo ">>> HMaster 就绪，log_stats 表可见（第 $i 次检测）"
    READY=1
    break
  fi
  echo "  等待中... ($i/30，每次 6 秒)"
  sleep 6
done

echo "===== 5. 当前进程 ====="
jps | grep -E "HMaster|HRegionServer|HQuorumPeer"

echo "===== 6. HBase 表列表 ====="
echo "list" | hbase shell -n 2>/dev/null | grep -v "SLF4J\|log4j\|^$"

if [ "$READY" -eq 1 ]; then
  echo "===== 7. 完整查询验证（内嵌，无需其他文件）====="
  hbase shell -n 2>/dev/null <<'EOF' | grep -v "SLF4J\|log4j\|^$"
get 'log_stats', 'status_200_2026-12-01'
get 'log_stats', 'keyword_hadoop_2026-12-01'
scan 'log_stats', {STARTROW => 'status_', STOPROW => 'status;', LIMIT => 10}
scan 'log_stats', {FILTER => "PrefixFilter('status_')", LIMIT => 10}
count 'log_stats'
EOF
else
  echo "【提示】等待超时，HMaster 仍未就绪。请把本脚本输出截图发我，"
  echo "        可能需要检查 /opt/hbase/logs/ 下的 master 日志。"
fi

echo "########## 修复脚本执行完毕 ##########"

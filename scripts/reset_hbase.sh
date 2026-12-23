#!/bin/bash
# ============================================================
# HBase 彻底重置 + 重建数据（一键，自包含）
# 场景：HMaster 卡在初始化 / No meta znode / Server is not running yet
# 原理：清掉损坏的 HBase 状态 → 回到空集群 → HMaster 快速就绪
#       再用仍在 HDFS 上的 MR 结果（/tmp/logproject/output）重新写入
# 数据不会真丢：源数据在 HDFS 的 /tmp/logproject，重建只要几秒
# 用法：bash reset_hbase.sh
# ============================================================

export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin:/usr/local/hadoop/bin:/usr/local/hadoop/sbin
source /etc/profile.d/bigdata_env.sh 2>/dev/null
export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin
export HADOOP_CLASSPATH="$(hbase classpath)"

echo "########## HBase 彻底重置开始 ##########"

echo "===== 1. 强制杀掉所有 HBase 进程 ====="
for p in HRegionServer HMaster HQuorumPeer; do
  pids=$(jps | grep -w "$p" | awk '{print $1}')
  if [ -n "$pids" ]; then
    echo "  杀掉 $p : $pids"
    kill -9 $pids 2>/dev/null || true
  fi
done
sleep 6
echo "--- 残留进程（应为空）---"
jps | grep -E "HMaster|HRegionServer|HQuorumPeer" || echo "  已全部停止"

echo "===== 2. 清空 HDFS 上的 HBase 数据目录 ====="
hdfs dfs -rm -r -f /hbase
echo "  已删除 HDFS /hbase"

echo "===== 3. 清空本地 ZK 数据 ====="
rm -rf /opt/hbase/zkdata/*
echo "  已清空 /opt/hbase/zkdata/"

echo "===== 3.5 限制 HBase 内存（防止再次假死）====="
sed -i '/export HBASE_HEAPSIZE=/d; /export HBASE_MASTER_OPTS=/d; /export HBASE_REGIONSERVER_OPTS=/d' /opt/hbase/conf/hbase-env.sh
echo "export HBASE_HEAPSIZE=512" >> /opt/hbase/conf/hbase-env.sh
echo "export HBASE_MASTER_OPTS='-Xms256m -Xmx512m'" >> /opt/hbase/conf/hbase-env.sh
echo "export HBASE_REGIONSERVER_OPTS='-Xms256m -Xmx512m'" >> /opt/hbase/conf/hbase-env.sh
echo "  已将 Master/RegionServer 内存限制为 512M"

echo "===== 4. 重新启动 HBase（空集群，启动很快）====="
start-hbase.sh
echo "  已发出启动命令，等待 40 秒让 HMaster 充分初始化..."
sleep 40

echo "===== 5. 等待 HMaster 就绪（每次检测带超时保护）====="
READY=0
for i in $(seq 1 8); do
  OUT=$(timeout 20 bash -c 'echo "list" | hbase shell -n' 2>/dev/null | grep -v "SLF4J\|log4j")
  if echo "$OUT" | grep -q "TABLE"; then
    echo ">>> HMaster 就绪（第 $i 次检测，表列表：）"
    echo "$OUT"
    READY=1
    break
  fi
  echo "  等待中... ($i/8)"
  sleep 5
done

if [ "$READY" -ne 1 ]; then
  echo "【失败】HMaster 仍未就绪。请把本脚本输出 + 以下日志截图发我："
  tail -30 /opt/hbase/logs/*master*.log
  echo "########## 重置脚本结束（未就绪）##########"
  exit 1
fi

echo "===== 6. 创建结果表 log_stats ====="
echo "create 'log_stats', {NAME => 'info', VERSIONS => 1}" | hbase shell -n 2>/dev/null | grep -v "SLF4J\|log4j"

echo "===== 7. 把 MR 结果从 HDFS 拉到本地 ====="
cd /root/log-analysis-project
hdfs dfs -get -f /tmp/logproject/output/status/part-r-00000 ./status_result.txt
hdfs dfs -get -f /tmp/logproject/output/keyword/part-r-00000 ./keyword_result.txt
echo "  结果文件："
wc -l ./status_result.txt ./keyword_result.txt

echo "===== 8. 重新写入 HBase ====="
export HADOOP_CLASSPATH=$(hbase classpath)
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter status ./status_result.txt
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter keyword ./keyword_result.txt

echo "===== 9. 查询验证 ====="
hbase shell -n 2>/dev/null <<'EOF' | grep -v "SLF4J\|log4j\|^$"
get 'log_stats', 'status_200_2026-12-01'
get 'log_stats', 'keyword_hadoop_2026-12-01'
scan 'log_stats', {STARTROW => 'status_', STOPROW => 'status;', LIMIT => 10}
count 'log_stats'
EOF

echo "########## 重置脚本执行完毕 ##########"

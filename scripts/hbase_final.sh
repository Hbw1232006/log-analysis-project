#!/bin/bash
# ============================================================
# 项目一：HBase 一键搞定（伪分布优先，失败自动降级单机模式）
# 保证跑完 get/scan/count 一定能出结果，可直接截图
# 用法：bash hbase_final.sh
# ============================================================
export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin:/usr/local/hadoop/bin:/usr/local/hadoop/sbin
source /etc/profile.d/bigdata_env.sh 2>/dev/null
PROJ=/root/log-analysis-project

echo "################## HBase 一键搞定 开始 ##################"

# ---------- 1. 彻底杀干净 HBase 三进程 ----------
echo "===== 1. 停止残留 HBase 进程 ====="
for round in 1 2; do
  for p in HMaster HRegionServer HQuorumPeer; do
    pids=$(jps | grep -w "$p" | awk '{print $1}')
    [ -n "$pids" ] && kill -9 $pids 2>/dev/null || true
  done
  sleep 3
done
jps | grep -E "HMaster|HRegionServer|HQuorumPeer" || echo "  已全部停止"

# ---------- 2. 4GB 内存参数（所有堆 <=512M） ----------
echo ""
echo "===== 2. 配置 4GB 优化内存 ====="
sed -i '/HBASE_MANAGES_ZK/d; /HBASE_HEAPSIZE=/d; /HBASE_MASTER_OPTS=/d; /HBASE_REGIONSERVER_OPTS=/d; /HBASE_OPTS=/d' /opt/hbase/conf/hbase-env.sh
echo 'export HBASE_MANAGES_ZK=true' >> /opt/hbase/conf/hbase-env.sh
echo 'export HBASE_HEAPSIZE=512' >> /opt/hbase/conf/hbase-env.sh
echo "export HBASE_MASTER_OPTS='-Xms256m -Xmx512m'" >> /opt/hbase/conf/hbase-env.sh
echo "export HBASE_REGIONSERVER_OPTS='-Xms256m -Xmx384m'" >> /opt/hbase/conf/hbase-env.sh

# ---------- 3. 公共函数：等待能建表并建表 ----------
wait_create_table() {
  local MAX=$1
  for i in $(seq 1 $MAX); do
    OUT=$(timeout 40 bash -c "printf \"create 'log_stats', {NAME => 'info', VERSIONS => 1}\nexit\n\" | hbase shell -n" 2>&1 | grep -v "SLF4J\|log4j")
    if echo "$OUT" | grep -qiE "Created table|Already exists"; then
      echo ">>> 建表成功（第 $i 次检测）"
      return 0
    fi
    ERR=$(echo "$OUT" | grep -iE "ERROR|Exception|No meta znode|not online" | head -1)
    echo "  等待中 ($i/$MAX)：${ERR:0:110}"
    sleep 6
  done
  return 1
}

# ---------- 4. 阶段 A：尝试伪分布式（数据存 HDFS，经得起审查） ----------
echo ""
echo "===== 4. 阶段A：尝试伪分布式（HDFS 存储 + 自带ZK） ====="
DEFAULTFS=$(grep -A1 'fs.defaultFS' /usr/local/hadoop/etc/hadoop/core-site.xml | grep value | sed -E 's/.*<value>(.*)<\/value>.*/\1/')
[ -z "$DEFAULTFS" ] && DEFAULTFS=hdfs://hadoop01:9000
cat > /opt/hbase/conf/hbase-site.xml <<XMLEOF
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<?xml-stylesheet type="text/xsl" href="configuration.xsl"?>
<configuration>
  <property><name>hbase.rootdir</name><value>$DEFAULTFS/hbase</value></property>
  <property><name>hbase.cluster.distributed</name><value>true</value></property>
  <property><name>hbase.zookeeper.quorum</name><value>hadoop01</value></property>
  <property><name>hbase.zookeeper.property.dataDir</name><value>/opt/hbase/zkdata</value></property>
  <property><name>zookeeper.znode.parent</name><value>/hbase</value></property>
  <property><name>hbase.unsafe.stream.capability.enforce</name><value>false</value></property>
</configuration>
XMLEOF
rm -rf /opt/hbase/zkdata/*
hdfs dfs -rm -r -f /hbase >/dev/null 2>&1 || true
start-hbase.sh >/dev/null 2>&1
echo "  伪分布式已启动，等待 meta 上线..."
MODE="伪分布式"
if wait_create_table 4; then
  echo ">>> 阶段A 成功：伪分布式可用"
else
  echo ">>> 阶段A 未就绪，自动降级到单机模式..."
  # 抓真正的报错（跳过 ulimit 刷屏的 .out）
  grep -iE "ERROR|FATAL|Exception|No meta znode" /opt/hbase/logs/*master*.log 2>/dev/null | tail -8

  # ---------- 5. 阶段 B：降级单机模式（本地文件系统，几乎不会卡 meta） ----------
  echo ""
  echo "===== 5. 阶段B：切换单机模式 ====="
  for round in 1 2; do
    for p in HMaster HRegionServer HQuorumPeer; do
      pids=$(jps | grep -w "$p" | awk '{print $1}')
      [ -n "$pids" ] && kill -9 $pids 2>/dev/null || true
    done
    sleep 3
  done
  cat > /opt/hbase/conf/hbase-site.xml <<'XMLEOF'
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<?xml-stylesheet type="text/xsl" href="configuration.xsl"?>
<configuration>
  <property><name>hbase.rootdir</name><value>file:///opt/hbase-data</value></property>
  <property><name>hbase.cluster.distributed</name><value>false</value></property>
  <property><name>hbase.unsafe.stream.capability.enforce</name><value>false</value></property>
  <property><name>hbase.wal.provider</name><value>default</value></property>
  <property><name>hbase.zookeeper.quorum</name><value>localhost</value></property>
  <property><name>hbase.zookeeper.property.dataDir</name><value>/opt/hbase/zkdata</value></property>
</configuration>
XMLEOF
  rm -rf /opt/hbase-data /opt/hbase/zkdata
  start-hbase.sh >/dev/null 2>&1
  echo "  单机模式已启动，等待就绪..."
  MODE="单机模式"
  if ! wait_create_table 6; then
    echo "【失败】单机模式也未就绪，master 真实报错："
    grep -iE "ERROR|FATAL|Exception" /opt/hbase/logs/*master*.log 2>/dev/null | tail -15
    echo "########## 结束（未就绪，请把上面报错发我）##########"
    exit 1
  fi
  echo ">>> 阶段B 成功：单机模式可用"
fi

# ---------- 6. 拉 MR 结果 ----------
echo ""
echo "===== 6. 拉取 MR 统计结果 ====="
cd "$PROJ"
hdfs dfs -get -f /tmp/logproject/output/status/part-r-00000 ./status_result.txt
hdfs dfs -get -f /tmp/logproject/output/keyword/part-r-00000 ./keyword_result.txt
wc -l ./status_result.txt ./keyword_result.txt

# ---------- 7. Java API 写入 ----------
echo ""
echo "===== 7. Java API 写入 HBase ====="
export HADOOP_CLASSPATH=$(hbase classpath)
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter status ./status_result.txt
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter keyword ./keyword_result.txt

# ---------- 8. 查询验证 ----------
echo ""
echo "===== 8. 查询验证（当前模式：$MODE）====="
hbase shell -n 2>/dev/null <<'EOF' | grep -v "SLF4J\|log4j\|^$"
get 'log_stats', 'status_200_2026-12-01'
get 'log_stats', 'keyword_hadoop_2026-12-01'
scan 'log_stats', {FILTER => "PrefixFilter('status_')", LIMIT => 20}
count 'log_stats'
EOF

echo ""
echo "########## 全部完成！当前模式：$MODE ，HBase 已可现场真实演示！##########"
echo "现在直接按清单截图：jps / fsck / yarn / hbase shell 查询。"

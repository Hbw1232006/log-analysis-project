#!/bin/bash
# ============================================================
# HBase 切换单机模式 + 重建数据（一键，自包含）
# 场景：内存小/32位系统导致分布式 HBase（ZK+HDFS+HMaster）起不来
# 单机模式：数据存本地、不需要独立 ZK，启动快、稳定，课程设计演示足够
# 用法：bash switch_standalone.sh
# ============================================================

export PATH=$PATH:/opt/hbase/bin:/opt/hive/bin:/usr/local/hadoop/bin:/usr/local/hadoop/sbin

echo "########## 切换 HBase 单机模式 ##########"

echo "===== 1. 强制杀掉所有 HBase 进程 ====="
for p in HRegionServer HMaster HQuorumPeer; do
  pids=$(jps | grep -w "$p" | awk '{print $1}')
  if [ -n "$pids" ]; then
    echo "  杀掉 $p : $pids"
    kill -9 $pids 2>/dev/null || true
  fi
done
sleep 5
jps | grep -E "HMaster|HRegionServer|HQuorumPeer" || echo "  已全部停止"

echo "===== 2. 写单机模式配置 hbase-site.xml ====="
cat > /opt/hbase/conf/hbase-site.xml <<'XMLEOF'
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<?xml-stylesheet type="text/xsl" href="configuration.xsl"?>
<configuration>
  <property>
    <name>hbase.rootdir</name>
    <value>file:///opt/hbase-data</value>
  </property>
  <property>
    <name>hbase.cluster.distributed</name>
    <value>false</value>
  </property>
  <property>
    <name>hbase.unsafe.stream.capability.enforce</name>
    <value>false</value>
  </property>
  <property>
    <name>hbase.wal.provider</name>
    <value>default</value>
  </property>
  <property>
    <name>hbase.zookeeper.quorum</name>
    <value>localhost</value>
  </property>
  <property>
    <name>hbase.zookeeper.property.dataDir</name>
    <value>/opt/hbase/zkdata</value>
  </property>
</configuration>
XMLEOF
echo "  已写入单机模式配置（数据存本地 /opt/hbase-data）"

echo "===== 3. 配置 hbase-env.sh（自带 ZK、限制内存）====="
sed -i '/HBASE_MANAGES_ZK/d; /HBASE_HEAPSIZE=/d; /HBASE_MASTER_OPTS=/d; /HBASE_REGIONSERVER_OPTS=/d' /opt/hbase/conf/hbase-env.sh
echo "export HBASE_MANAGES_ZK=true" >> /opt/hbase/conf/hbase-env.sh
echo "export HBASE_HEAPSIZE=512" >> /opt/hbase/conf/hbase-env.sh
echo "export HBASE_MASTER_OPTS='-Xms256m -Xmx512m'" >> /opt/hbase/conf/hbase-env.sh
echo "  已配置"

echo "===== 4. 清空旧数据（单机模式用本地目录）====="
rm -rf /opt/hbase-data /opt/hbase/zkdata
echo "  已清空"

echo "===== 5. 启动 HBase（单机模式，约 20 秒）====="
start-hbase.sh
sleep 20

echo "===== 6. 检测就绪 ====="
READY=0
for i in $(seq 1 6); do
  OUT=$(timeout 15 bash -c 'echo "list" | hbase shell -n' 2>/dev/null | grep -v "SLF4J\|log4j")
  if echo "$OUT" | grep -q "TABLE"; then
    echo ">>> HMaster 就绪！"
    READY=1
    break
  fi
  echo "  等待中 ($i/6)"
  sleep 5
done

if [ "$READY" -ne 1 ]; then
  echo "【失败】HMaster 仍未就绪，以下为 .out 日志末尾："
  tail -30 /opt/hbase/logs/*master*.out
  echo "########## 结束（未就绪）##########"
  exit 1
fi

echo "===== 7. 创建结果表 log_stats ====="
echo "create 'log_stats', {NAME => 'info', VERSIONS => 1}" | hbase shell -n 2>/dev/null | grep -v "SLF4J\|log4j"

echo "===== 8. 从 MR 结果重新写入 ====="
cd /root/log-analysis-project
hdfs dfs -get -f /tmp/logproject/output/status/part-r-00000 ./status_result.txt
hdfs dfs -get -f /tmp/logproject/output/keyword/part-r-00000 ./keyword_result.txt
echo "  结果文件行数："
wc -l ./status_result.txt ./keyword_result.txt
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

echo "########## 单机模式切换完成 ##########"

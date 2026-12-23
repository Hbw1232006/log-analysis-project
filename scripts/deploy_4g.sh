#!/bin/bash
# ============================================================
# 项目一：4GB 内存节点一键优化 + 全链路真实演示脚本
# 适用：主节点内存 4GB（兼容 32 位 / 64 位 CentOS）
# 目标：把 Hadoop / Hive / HBase 各组件 JVM 堆控制在 4GB 内，
#       让 HBase 伪分布式（自带 ZooKeeper）稳定启动，并完整
#       完成 建表 -> Java API 写入 -> get/Scan/Filter 查询验证
#
# 内存预算（4GB 物理内存，给系统留约 800MB 余量）：
#   NameNode 256m / DataNode 256m / SecondaryNameNode 128m
#   ResourceManager 256m / NodeManager 384m
#   HMaster 256m / HRegionServer 384m / ZooKeeper(自带)
#   各组件堆均 <= 512m，32 位 JVM 也不会触及单进程上限
#
# 用法：把本脚本拖进虚拟机 /root/ 后执行：
#       bash deploy_4g.sh
# ============================================================

export PATH=$PATH:/usr/local/hadoop/bin:/usr/local/hadoop/sbin:/opt/hive/bin:/opt/hbase/bin

# ---------- 0. 基础环境探测 ----------
HADOOP_HOME=${HADOOP_HOME:-$(dirname $(dirname $(which hadoop 2>/dev/null)))}
if [ -z "$HADOOP_HOME" ] || [ ! -f "$HADOOP_HOME/etc/hadoop/hadoop-env.sh" ]; then
  for d in /usr/local/hadoop /opt/hadoop /usr/local/hadoop-3.3.6; do
    if [ -f "$d/etc/hadoop/hadoop-env.sh" ]; then HADOOP_HOME=$d; break; fi
  done
fi
if [ -z "$HADOOP_HOME" ]; then
  echo "【错误】找不到 Hadoop 安装目录，请确认 Hadoop 已安装并在 PATH 中。"
  exit 1
fi
HB_HOME=/opt/hbase
PROJ=/root/log-analysis-project
echo "########## 4GB 内存优化部署开始 ##########"
echo "HADOOP_HOME=$HADOOP_HOME"
echo "HBASE_HOME =$HB_HOME"
echo "工程目录   =$PROJ"
echo "系统位数   =$(getconf LONG_BIT) 位（uname -m: $(uname -m)）"
echo "物理内存   =$(free -m | awk '/Mem:/{print $2}') MB"
echo "可用内存   =$(free -m | awk '/Mem:/{print $7}') MB"

DEFAULTFS=$(hdfs getconf -confKey fs.defaultFS 2>/dev/null || echo "hdfs://hadoop01:9000")
NN_HOST=$(echo "$DEFAULTFS" | sed -E 's#hdfs://([^:/]+).*#\1#')
echo "fs.defaultFS=$DEFAULTFS   NameNode主机=$NN_HOST"

# ---------- 1. 停止所有 HBase 残留进程 ----------
echo ""
echo "===== 1. 停止 HBase 残留进程 ====="
for p in HRegionServer HMaster HQuorumPeer; do
  pids=$(jps | grep -w "$p" | awk '{print $1}')
  if [ -n "$pids" ]; then
    echo "  杀掉 $p : $pids"
    kill -9 $pids 2>/dev/null || true
  fi
done
sleep 4
jps | grep -E "HMaster|HRegionServer|HQuorumPeer" || echo "  HBase 进程已全部停止"

# ---------- 2. 写 Hadoop 内存优化（hadoop-env.sh）----------
echo ""
echo "===== 2. 优化 Hadoop 各进程 JVM 堆内存 ====="
HE="$HADOOP_HOME/etc/hadoop/hadoop-env.sh"
# 先清掉旧的堆设置，避免重复叠加
sed -i '/HADOOP_NAMENODE_OPTS=/d; /HADOOP_DATANODE_OPTS=/d; /HADOOP_SECONDARYNAMENODE_OPTS=/d; /HADOOP_CLIENT_OPTS=/d' "$HE"
cat >> "$HE" <<'EOF'
# ===== 4GB 内存优化：限制各守护进程堆，给 HBase 留出空间 =====
export HADOOP_NAMENODE_OPTS="-Xms128m -Xmx256m"
export HADOOP_DATANODE_OPTS="-Xms128m -Xmx256m"
export HADOOP_SECONDARYNAMENODE_OPTS="-Xms64m -Xmx128m"
export HADOOP_CLIENT_OPTS="-Xmx256m"
EOF
echo "  已写入 NameNode=256m DataNode=256m SecondaryNameNode=128m Client=256m"

# ---------- 3. 写 YARN 内存优化（yarn-site.xml / mapred-site.xml）----------
echo ""
echo "===== 3. 优化 YARN 容器内存 ====="
YS="$HADOOP_HOME/etc/hadoop/yarn-site.xml"
PY_BIN=$(command -v python3 || command -v python)
"$PY_BIN" - "$YS" <<'PY' 2>/dev/null || true
import sys, re
p = sys.argv[1]
s = open(p, encoding='utf-8').read()
props = {
  'yarn.nodemanager.resource.memory-mb': '1024',
  'yarn.scheduler.minimum-allocation-mb': '256',
  'yarn.scheduler.maximum-allocation-mb': '1024',
}
for k, v in props.items():
    pat = r'<property>\s*<name>' + re.escape(k) + r'</name>.*?</property>'
    block = '<property><name>%s</name><value>%s</value></property>' % (k, v)
    if re.search(pat, s, re.S):
        s = re.sub(pat, block, s, flags=re.S)
    else:
        s = s.replace('</configuration>', '  ' + block + '\n</configuration>')
open(p, 'w', encoding='utf-8').write(s)
PY
echo "  已设置 NodeManager 可用内存 1024m，容器上限 1024m"

# ---------- 4. 写 HBase 内存优化 + 伪分布式配置 ----------
echo ""
echo "===== 4. 优化 HBase 内存并恢复伪分布式配置 ====="
HBE="$HB_HOME/conf/hbase-env.sh"
sed -i '/HBASE_MANAGES_ZK/d; /HBASE_HEAPSIZE=/d; /HBASE_MASTER_OPTS=/d; /HBASE_REGIONSERVER_OPTS=/d; /HBASE_OPTS=/d' "$HBE"
if ! grep -q "^export JAVA_HOME" "$HBE"; then
  JH=$(dirname $(dirname $(readlink -f $(which java))))
  echo "export JAVA_HOME=$JH" >> "$HBE"
fi
cat >> "$HBE" <<'EOF'
# ===== 4GB 内存优化：自带 ZK + 限制 Master / RegionServer 堆 =====
export HBASE_MANAGES_ZK=true
export HBASE_HEAPSIZE=512
export HBASE_MASTER_OPTS="-Xms128m -Xmx256m"
export HBASE_REGIONSERVER_OPTS="-Xms128m -Xmx384m"
export HBASE_OPTS="-Xmx256m"
EOF
echo "  已写入 HBase Master=256m RegionServer=384m HBASE_HEAPSIZE=512"

cat > "$HB_HOME/conf/hbase-site.xml" <<XMLEOF
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<?xml-stylesheet type="text/xsl" href="configuration.xsl"?>
<configuration>
  <property>
    <name>hbase.rootdir</name>
    <value>$DEFAULTFS/hbase</value>
  </property>
  <property>
    <name>hbase.cluster.distributed</name>
    <value>true</value>
  </property>
  <property>
    <name>hbase.zookeeper.quorum</name>
    <value>$NN_HOST</value>
  </property>
  <property>
    <name>hbase.zookeeper.property.dataDir</name>
    <value>/opt/hbase/zkdata</value>
  </property>
  <property>
    <name>hbase.zookeeper.property.clientPort</name>
    <value>2181</value>
  </property>
  <property>
    <name>hbase.unsafe.stream.capability.enforce</name>
    <value>false</value>
  </property>
</configuration>
XMLEOF
echo "  已恢复伪分布式 hbase-site.xml（数据存 HDFS，自带 ZooKeeper）"

# ---------- 5. 清理残留状态（确保干净启动）----------
echo ""
echo "===== 5. 清理残留的 ZK / HDFS HBase 状态 ====="
rm -rf /opt/hbase/zkdata/*
hdfs dfs -rm -r -f /hbase >/dev/null 2>&1 || true
echo "  已清空 /opt/hbase/zkdata 与 HDFS /hbase"

# ---------- 6. 重启 Hadoop 使新内存配置生效 ----------
echo ""
echo "===== 6. 重启 Hadoop 集群（使内存配置生效）====="
stop-all.sh >/dev/null 2>&1 || true
sleep 3
start-all.sh >/dev/null 2>&1 || true
echo "  等待 NameNode / ResourceManager 稳定（20 秒）..."
sleep 20
echo "--- Hadoop 进程 ---"
jps | grep -E "NameNode|DataNode|ResourceManager|NodeManager|SecondaryNameNode"

# 确保 Hive 临时目录权限
hdfs dfs -chmod -R 777 /tmp/hive /user/hive >/dev/null 2>&1 || true

# ---------- 7. 启动 HBase 并等待 HMaster 就绪 ----------
echo ""
echo "===== 7. 启动 HBase 并等待 HMaster 就绪 ====="
start-hbase.sh
READY=0
for i in $(seq 1 15); do
  # 用 status 的 "live servers" 判断就绪：空集群 list 不打印 TABLE，不能用 list 判断
  OUT=$(timeout 20 bash -c 'echo "status" | hbase shell -n' 2>/dev/null | grep -v "SLF4J\|log4j")
  if echo "$OUT" | grep -qi "live servers"; then
    echo ">>> HMaster 就绪（第 $i 次检测）"
    READY=1
    break
  fi
  echo "  等待中... ($i/15，每次 6 秒)"
  sleep 6
done

echo ""
echo "--- 当前全部进程（应含 HMaster / HRegionServer / HQuorumPeer）---"
jps | grep -E "NameNode|DataNode|ResourceManager|NodeManager|HMaster|HRegionServer|HQuorumPeer"

if [ "$READY" -ne 1 ]; then
  echo ""
  echo "【提示】HMaster 暂未就绪，查看 master 日志末尾："
  tail -25 /opt/hbase/logs/*master*.log 2>/dev/null
  echo "请把本脚本输出 + 日志截图发我，进一步定位。"
  echo "########## 部署脚本结束（HBase 未就绪）##########"
  exit 1
fi

# ---------- 8. 建表 + 写入 + 查询验证 ----------
echo ""
echo "===== 8. 创建结果表 log_stats ====="
echo "create 'log_stats', {NAME => 'info', VERSIONS => 1}" | hbase shell -n 2>/dev/null | grep -v "SLF4J\|log4j"

echo ""
echo "===== 9. 从 HDFS 拉取 MR 统计结果 ====="
cd "$PROJ"
hdfs dfs -get -f /tmp/logproject/output/status/part-r-00000 ./status_result.txt
hdfs dfs -get -f /tmp/logproject/output/keyword/part-r-00000 ./keyword_result.txt
echo "  结果文件行数："
wc -l ./status_result.txt ./keyword_result.txt

echo ""
echo "===== 10. Java API 写入 HBase ====="
export HADOOP_CLASSPATH=$(hbase classpath)
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter status ./status_result.txt
hadoop jar target/log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter keyword ./keyword_result.txt

echo ""
echo "===== 11. HBase 查询验证（get / Scan / 前缀过滤 / 计数）====="
hbase shell -n 2>/dev/null <<'EOF' | grep -v "SLF4J\|log4j\|^$"
get 'log_stats', 'status_200_2026-12-01'
get 'log_stats', 'keyword_hadoop_2026-12-01'
scan 'log_stats', {STARTROW => 'status_', STOPROW => 'status;', LIMIT => 10}
scan 'log_stats', {FILTER => "PrefixFilter('status_')", LIMIT => 10}
scan 'log_stats', {FILTER => "ValueFilter(=, 'binary:69945')"}
count 'log_stats'
EOF

echo ""
echo "########## 4GB 优化部署完成，HBase 已可现场真实演示！##########"
echo "内存占用概览："
free -m

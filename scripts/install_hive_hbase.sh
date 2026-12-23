#!/bin/bash
# ============================================================
# 项目一：Hive + HBase 一键安装脚本（单机伪分布式，课程设计演示用）
# 用法：把本脚本和 apache-hive-3.1.3-bin.tar.gz、hbase-2.5.6-bin.tar.gz
#       一起放到 /root/ 下，然后执行：bash install_hive_hbase.sh
# 说明：
#   - Hive 用内置 Derby 元数据库，最省事，演示足够
#   - HBase 单机伪分布式，数据目录指向 HDFS，用自带 ZooKeeper
#   - 自动处理 Hive 3.x 与 Hadoop 3.x 的 guava / log4j 冲突
# ============================================================

set -e   # 遇到错误立即停止

echo "########## 开始安装 Hive + HBase ##########"

# ---------- 0. 检查安装包是否就位 ----------
HIVE_TGZ=/root/apache-hive-3.1.3-bin.tar.gz
HBASE_TGZ=/root/hbase-2.5.6-bin.tar.gz
for f in "$HIVE_TGZ" "$HBASE_TGZ"; do
  if [ ! -f "$f" ]; then
    echo "【错误】找不到安装包：$f"
    echo "请先把两个 tar.gz 上传到 /root/ 目录再执行本脚本。"
    exit 1
  fi
  echo "找到安装包：$f ($(du -h "$f" | cut -f1))"
done

# ---------- 1. 探测 Hadoop 环境 ----------
echo "===== 1. 探测 Hadoop 环境 ====="
export HADOOP_HOME=${HADOOP_HOME:-$(dirname $(dirname $(which hadoop 2>/dev/null)))}
echo "HADOOP_HOME=$HADOOP_HOME"
# 探测 NameNode 地址（从 core-site.xml 取 fs.defaultFS）
DEFAULTFS=$(hdfs getconf -confKey fs.defaultFS 2>/dev/null || echo "hdfs://hadoop01:9000")
echo "fs.defaultFS=$DEFAULTFS"
NN_HOST=$(echo "$DEFAULTFS" | sed -E 's#hdfs://([^:/]+).*#\1#')
echo "NameNode主机=$NN_HOST"
java -version 2>&1 | head -1

# ============================================================
# 第一部分：安装 Hive 3.1.3
# ============================================================
echo "########## 安装 Hive 3.1.3 ##########"

if [ -d /opt/hive ]; then
  echo "Hive 已存在，跳过解压（如需重装请先 rm -rf /opt/hive）"
else
  echo "===== 解压 Hive ====="
  tar -xzf "$HIVE_TGZ" -C /opt/
  mv /opt/apache-hive-3.1.3-bin /opt/hive
  echo "Hive 解压到 /opt/hive"
fi

# 处理 Hive 3.x 与 Hadoop 3.x 的 guava 冲突（关键！否则启动报 NoSuchMethodError）
echo "===== 处理 guava 冲突 ====="
HADOOP_GUAVA=$(ls $HADOOP_HOME/share/hadoop/common/lib/guava-*.jar 2>/dev/null | head -1)
if [ -n "$HADOOP_GUAVA" ]; then
  rm -f /opt/hive/lib/guava-*.jar
  cp "$HADOOP_GUAVA" /opt/hive/lib/
  echo "已替换 guava 为 Hadoop 版本：$(basename $HADOOP_GUAVA)"
fi

# 写 hive-site.xml（Derby 元数据库 + 仓库目录）
echo "===== 配置 hive-site.xml ====="
cat > /opt/hive/conf/hive-site.xml <<'XMLEOF'
<?xml version="1.0" encoding="UTF-8" standalone="no"?>
<?xml-stylesheet type="text/xsl" href="configuration.xsl"?>
<configuration>
  <property>
    <name>javax.jdo.option.ConnectionURL</name>
    <value>jdbc:derby:;databaseName=/opt/hive/metastore_db;create=true</value>
    <description>Derby 元数据库本地存储</description>
  </property>
  <property>
    <name>javax.jdo.option.ConnectionDriverName</name>
    <value>org.apache.derby.jdbc.EmbeddedDriver</value>
  </property>
  <property>
    <name>javax.jdo.option.ConnectionUserName</name>
    <value>APP</value>
  </property>
  <property>
    <name>javax.jdo.option.ConnectionPassword</name>
    <value>mine</value>
  </property>
  <property>
    <name>hive.metastore.warehouse.dir</name>
    <value>/user/hive/warehouse</value>
  </property>
  <property>
    <name>hive.exec.scratchdir</name>
    <value>/tmp/hive</value>
  </property>
  <property>
    <name>hive.metastore.schema.verification</name>
    <value>false</value>
  </property>
  <property>
    <name>datanucleus.schema.autoCreateAll</name>
    <value>true</value>
  </property>
  <property>
    <name>hive.cli.print.header</name>
    <value>true</value>
  </property>
  <property>
    <name>hive.resultset.use.unique.column.names</name>
    <value>false</value>
  </property>
</configuration>
XMLEOF

# 创建 HDFS 仓库目录（给 777 权限，否则 root 用户写不进去）
hdfs dfs -mkdir -p /user/hive/warehouse
hdfs dfs -mkdir -p /tmp/hive
hdfs dfs -chmod -R 777 /tmp/hive
hdfs dfs -chmod -R 777 /user/hive

# 初始化 Derby 元数据库（只需一次）
echo "===== 初始化 Hive 元数据库 ====="
if [ -d /opt/hive/metastore_db ]; then
  echo "元数据库已存在，跳过初始化"
else
  /opt/hive/bin/schematool -dbType derby -initSchema || echo "【警告】schema初始化报错，若已存在可忽略"
fi

# ============================================================
# 第二部分：安装 HBase 2.5.6
# ============================================================
echo "########## 安装 HBase 2.5.6 ##########"

if [ -d /opt/hbase ]; then
  echo "HBase 已存在，跳过解压"
else
  echo "===== 解压 HBase ====="
  tar -xzf "$HBASE_TGZ" -C /opt/
  mv /opt/hbase-2.5.6 /opt/hbase
  echo "HBase 解压到 /opt/hbase"
fi

# 写 hbase-site.xml（数据存 HDFS，自带 ZooKeeper）
echo "===== 配置 hbase-site.xml ====="
cat > /opt/hbase/conf/hbase-site.xml <<XMLEOF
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
    <name>hbase.unsafe.stream.capability.enforce</name>
    <value>false</value>
  </property>
</configuration>
XMLEOF

# 配置 hbase-env.sh：用自带 ZooKeeper
echo "===== 配置 hbase-env.sh ====="
if ! grep -q "HBASE_MANAGES_ZK" /opt/hbase/conf/hbase-env.sh; then
  echo "export HBASE_MANAGES_ZK=true" >> /opt/hbase/conf/hbase-env.sh
fi
if ! grep -q "^export JAVA_HOME" /opt/hbase/conf/hbase-env.sh; then
  JH=$(dirname $(dirname $(readlink -f $(which java))))
  echo "export JAVA_HOME=$JH" >> /opt/hbase/conf/hbase-env.sh
fi

# ---------- 3. 配置环境变量 ----------
echo "===== 3. 配置环境变量 ====="
if [ ! -f /etc/profile.d/bigdata_env.sh ]; then
  cat > /etc/profile.d/bigdata_env.sh <<'ENVEOF'
export HIVE_HOME=/opt/hive
export HBASE_HOME=/opt/hbase
export PATH=$PATH:$HIVE_HOME/bin:$HBASE_HOME/bin
ENVEOF
  echo "已写入 /etc/profile.d/bigdata_env.sh"
fi
source /etc/profile.d/bigdata_env.sh
export HIVE_HOME=/opt/hive
export HBASE_HOME=/opt/hbase
export PATH=$PATH:$HIVE_HOME/bin:$HBASE_HOME/bin

# ---------- 4. 启动服务 ----------
echo "===== 4. 启动 HBase ====="
/opt/hbase/bin/start-hbase.sh
sleep 8

echo "===== 5. 验证安装 ====="
echo "--- jps 进程（应有 HMaster）---"
jps

echo "--- Hive 版本验证 ---"
/opt/hive/bin/hive --version 2>&1 | head -3

echo "--- HBase 表列表验证 ---"
echo "list" | /opt/hbase/bin/hbase shell -n 2>/dev/null | tail -5

echo "########## 安装完成！##########"
echo "如果 jps 里有 HMaster、Hive 能显示版本，就成功了。"
echo "接下来重新打开一个终端（让环境变量生效），即可运行："
echo "  hive -f scripts/hive_analysis.hql"
echo "  bash scripts/hbase_init.sh"
echo "  bash scripts/hbase_query.sh"

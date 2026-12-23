#!/bin/bash
# 一次性根治 Hive 的 StringIndexOutOfBoundsException: -1（SLF4J 多绑定冲突）
# 只移走 Hive 侧多余的 SLF4J 绑定 jar，保留 log4j-api/core，让 Hive 统一用 Hadoop 的 slf4j-reload4j
source /etc/profile.d/bigdata_env.sh 2>/dev/null
cd /root/log-analysis-project

echo "============================================================"
echo " 1. 冲突 jar 现状"
echo "============================================================"
echo "-- /opt/hive/lib 的日志/SLF4J jar --"
ls /opt/hive/lib/ 2>/dev/null | grep -iE 'slf4j|log4j' || true
echo "-- Hadoop 的 SLF4J 绑定 --"
ls "${HADOOP_HOME:-/usr/local/hadoop}/share/hadoop/common/lib/" 2>/dev/null | grep -iE 'slf4j' || true

DIS=/opt/hive/lib/.disabled
mkdir -p "$DIS"
echo ""
echo "============================================================"
echo " 2. 移走 Hive 侧多余的 SLF4J 绑定（不动 log4j-api/core，可还原）"
echo "============================================================"
for f in \
  /opt/hive/lib/log4j-slf4j-impl-*.jar \
  /opt/hive/lib/log4j-slf4j-impl-*.jar.bak \
  /opt/hive/lib/log4j-slf4j18-impl-*.jar \
  /opt/hive/lib/slf4j-log4j12-*.jar ; do
  if [ -f "$f" ]; then
    mv -f "$f" "$DIS/"
    echo "  已移走 $(basename "$f")"
  fi
done

echo ""
echo "  移走后 Hive 剩余日志 jar："
ls /opt/hive/lib/ 2>/dev/null | grep -iE 'slf4j|log4j' || echo "  （无）"

echo ""
echo "============================================================"
echo " 3. 清理窗口残留变量，直接跑 Hive 聚合查询"
echo "============================================================"
unset HADOOP_CLASSPATH CLASSPATH
/opt/hive/bin/hive -f scripts/hive_analysis.hql
RC=$?
echo ""
echo "============================================================"
echo " Hive 退出码: $RC   （0 且上面出现 200 69945 即成功，可截图）"
echo "============================================================"

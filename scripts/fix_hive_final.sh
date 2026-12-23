#!/bin/bash
# 对症修复 Hive 的 StringIndexOutOfBoundsException: -1
# 根因：log4j2 的 PropertiesConfigurationBuilder 解析被污染的 .properties 日志配置时越界
# 做法：还原被移走的 jar + 换一份极简干净的 log4j2 配置 + 清污染变量 + 干净启动
source /etc/profile.d/bigdata_env.sh 2>/dev/null
cd /root/log-analysis-project

echo "========== 1. 还原所有之前移走的 jar =========="
mv /opt/hive/lib/.disabled/*.jar /opt/hive/lib/ 2>/dev/null
for f in /opt/hive/lib/*.bak; do
  [ -f "$f" ] && mv "$f" "${f%.bak}" && echo "  还原 $(basename "$f")"
done
echo "  Hive 日志相关 jar："
ls /opt/hive/lib/ 2>/dev/null | grep -iE 'slf4j|log4j' | sed 's/^/    /'

echo ""
echo "========== 2. 换一份极简干净的 log4j2 配置（对症 -1）=========="
CFG=/opt/hive/conf/hive-log4j2.properties
[ -f "$CFG" ] && cp "$CFG" "$CFG.bak.$(date +%s)" && echo "  已备份原配置"
cat > "$CFG" <<'EOF'
status = error
name = HiveLog4j2
rootLogger.level = error
rootLogger.appenderRefs = stderr
rootLogger.appenderRef.stderr.ref = stderr
appender.stderr.type = Console
appender.stderr.name = stderr
appender.stderr.target = SYSTEM_ERR
appender.stderr.layout.type = PatternLayout
appender.stderr.layout.pattern = %m%n
EOF
echo "  已写入干净配置：$CFG"

echo ""
echo "========== 3. 清污染变量 + 指定干净配置 + 跑 Hive =========="
# 注意：-Dlog4j2.configurationFile 必须放 HADOOP_OPTS/HADOOP_CLIENT_OPTS，
# 绝不能放 HIVE_OPTS（会被 Hive 当成命令行参数，触发 usage: hive）
unset HIVE_OPTS HADOOP_CLASSPATH CLASSPATH JAVA_TOOL_OPTIONS _JAVA_OPTIONS HIVE_AUX_JARS_PATH
export HADOOP_OPTS="-Dlog4j2.configurationFile=file:$CFG"
export HADOOP_CLIENT_OPTS="-Dlog4j2.configurationFile=file:$CFG"
/opt/hive/bin/hive -f scripts/hive_analysis.hql
RC=$?
echo ""
echo "========== Hive 退出码: $RC （0 且出现 200 69945 即成功，可截图）=========="

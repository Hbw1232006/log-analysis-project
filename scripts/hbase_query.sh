#!/bin/bash
# ============================================================
# 项目一：HBase 查询与结果验证脚本
# 包含：单行 get、按前缀 Scan、Filter 过滤查询
# 运行：bash scripts/hbase_query.sh
# ============================================================

hbase shell <<'EOF'
# ---------- 1. 单行查询 get：按完整 RowKey 精确查询 ----------
# 查询 2026-12-01 状态码 200 的统计值
get 'log_stats', 'status_200_2026-12-01'

# 查询 2026-12-01 关键词 hadoop 的词频
get 'log_stats', 'keyword_hadoop_2026-12-01'

# ---------- 2. 范围查询 Scan：按 RowKey 前缀扫描 ----------
# 扫描所有状态码统计结果（前缀 status_）
scan 'log_stats', {STARTROW => 'status_', STOPROW => 'status;', LIMIT => 20}

# 扫描所有关键词统计结果（前缀 keyword_）
scan 'log_stats', {STARTROW => 'keyword_', STOPROW => 'keyword;', LIMIT => 20}

# ---------- 3. Filter 过滤查询：按列值过滤 ----------
# 使用 ValueFilter 找出统计值包含特定值的记录（演示 Filter 用法）
scan 'log_stats', {FILTER => "ValueFilter(=, 'substring:200')", LIMIT => 10}

# 使用 PrefixFilter 做 RowKey 前缀匹配过滤（HBase 2.x 正确写法）
scan 'log_stats', {FILTER => "PrefixFilter('status_')", LIMIT => 20}

# ---------- 4. 统计总行数 ----------
count 'log_stats'
EOF

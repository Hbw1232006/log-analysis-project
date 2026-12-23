#!/bin/bash
# ============================================================
# 项目一：HDFS 日志上传与分区存储脚本
# 功能：在 /input/logs/ 下按"日期"建立一级分区子目录，上传原始日志
# 运行：bash scripts/hdfs_upload.sh
# ============================================================

# 按官方要求上传到 /input/logs/ 目录，并按日期建立子目录
HDFS_BASE=/input/logs
LOCAL_LOG=data/access.log

echo "===== 1. 创建 HDFS 原始数据目录（官方要求 /input/logs/）====="
hdfs dfs -mkdir -p $HDFS_BASE

# 按日期建立子目录
echo "===== 2. 按日期建立分区子目录 ====="
for d in 2026-12-01 2026-12-02 2026-12-03 2026-12-04 2026-12-05; do
  hdfs dfs -mkdir -p $HDFS_BASE/$d
done

echo "===== 3. 上传原始日志到 HDFS ====="
hdfs dfs -put -f $LOCAL_LOG $HDFS_BASE/2026-12-01/access.log

echo "===== 4. 查看上传结果与目录结构 ====="
hdfs dfs -ls -R $HDFS_BASE

echo "===== 5. 查看文件大小与块/副本信息（截图用，证明实际副本数）====="
hdfs dfs -du -h $HDFS_BASE/2026-12-01/access.log
hdfs fsck $HDFS_BASE/2026-12-01/access.log -files -blocks -locations

echo "===== 6. 下载验证（可选） ====="
# hdfs dfs -get $HDFS_BASE/2026-12-01/access.log ./downloaded.log

echo "===== HDFS 上传完成 ====="

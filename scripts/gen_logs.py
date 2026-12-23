# -*- coding: utf-8 -*-
"""
生成项目一所需的 Web 访问日志数据（Python 3）。

日志格式（空格分隔，共 6 列，便于 MapReduce / Hive 统一解析）：
    时间        状态码   请求路径                 关键词     客户端IP        响应字节数
    2026-12-01T08:23:45  200  /api/search/hadoop  hadoop  192.168.1.10  256

字段说明：
    时间     ISO 格式 yyyy-MM-ddTHH:mm:ss，前 10 位即日期，用于 HDFS 按日期分区
    状态码   HTTP 状态码（200/301/404/500 等），用于状态码统计
    请求路径 含关键词的请求路径，用于观察访问分布
    关键词   本次访问的关键词，用于关键词词频统计
    客户端IP 模拟访问来源
    响应字节数 模拟响应大小

用法：
    python3 gen_logs.py                      # 默认生成 10 万行到 data/access.log
    python3 gen_logs.py 200000 data/access.log
"""
import sys
import random
import os
from datetime import datetime, timedelta

# 关键词池：贴近大数据主题，词频统计结果更有说服力
KEYWORDS = [
    "hadoop", "hive", "hbase", "spark", "yarn", "hdfs",
    "mapreduce", "flink", "kafka", "bigdata", "warehouse", "etl"
]
# 状态码分布：200 占多数，其余少量，模拟真实日志
STATUS_WEIGHTS = ["200"] * 70 + ["201"] * 5 + ["301"] * 5 + ["404"] * 8 + ["500"] * 4 + ["302"] * 8
ACTIONS = ["search", "view", "detail", "list", "download", "query"]
BASE_TIME = datetime(2026, 12, 1, 0, 0, 0)


def gen_one_line(rnd):
    """生成一行日志。"""
    # 日期分布在 12-01 ~ 12-05，便于按日期分区演示
    dt = BASE_TIME + timedelta(days=rnd.randint(0, 4), seconds=rnd.randint(0, 86399))
    ts = dt.strftime("%Y-%m-%dT%H:%M:%S")
    status = rnd.choice(STATUS_WEIGHTS)
    keyword = rnd.choice(KEYWORDS)
    path = "/api/%s/%s" % (rnd.choice(ACTIONS), keyword)
    ip = "192.168.%d.%d" % (rnd.randint(0, 20), rnd.randint(1, 254))
    size = rnd.randint(120, 9000)
    return "%s %s %s %s %s %d" % (ts, status, path, keyword, ip, size)


def main():
    total = int(sys.argv[1]) if len(sys.argv) > 1 else 100000
    out_path = sys.argv[2] if len(sys.argv) > 2 else os.path.join(
        os.path.dirname(os.path.dirname(os.path.abspath(__file__))), "data", "access.log"
    )
    rnd = random.Random(20261201)  # 固定种子，结果可复现
    os.makedirs(os.path.dirname(os.path.abspath(out_path)), exist_ok=True)

    with open(out_path, "w", encoding="utf-8") as f:
        for i in range(total):
            f.write(gen_one_line(rnd) + "\n")
            # 每 5000 行插入 1 条空行，专门用来演示 MapReduce 的空行过滤
            if i > 0 and i % 5000 == 0:
                f.write("\n")

    print("生成完成：%d 行日志 -> %s" % (total, out_path))


if __name__ == "__main__":
    main()

package com.coursedesign.loganalysis;

import org.apache.hadoop.conf.Configuration;
import org.apache.hadoop.hbase.HBaseConfiguration;
import org.apache.hadoop.hbase.TableName;
import org.apache.hadoop.hbase.client.Connection;
import org.apache.hadoop.hbase.client.ConnectionFactory;
import org.apache.hadoop.hbase.client.Put;
import org.apache.hadoop.hbase.client.Table;
import org.apache.hadoop.hbase.util.Bytes;

import java.io.BufferedReader;
import java.io.InputStreamReader;
import java.net.URI;
import java.text.SimpleDateFormat;
import java.util.Date;

/**
 * 用 Java API 把 MapReduce 统计结果写入 HBase 结果表。
 *
 * HBase 表设计：
 *   表名：log_stats
 *   RowKey：统计维度 + "_" + 日期，例如 status_200_2026-12-01 / keyword_hadoop_2026-12-01
 *   列族：info（存统计值 value 与更新时间 update_time）
 *       info:value        统计值
 *       info:update_time  写入时间
 *
 * 输入：本地或 HDFS 上的统计结果文件，每行 "维度值\t次数"，例如：200\t71234
 * 用法：
 *   hadoop jar log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter \
 *       status  /tmp/logproject/output/status/part-r-00000 2026-12-01
 *   hadoop jar log-analysis-1.0.jar com.coursedesign.loganalysis.HBaseWriter \
 *       keyword /tmp/logproject/output/keyword/part-r-00000 2026-12-01
 *
 * 参数1：统计类型 status 或 keyword
 * 参数2：统计结果文件路径（本地路径或 HDFS 路径）
 * 参数3（可选）：统计日期 yyyy-MM-dd，缺省为 2026-12-01
 */
public class HBaseWriter {

    private static final String TABLE_NAME = "log_stats";
    private static final String FAMILY = "info";
    private static final String DEFAULT_DATE = "2026-12-01";

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            System.err.println("用法: HBaseWriter <status|keyword> <统计结果文件路径> [统计日期 yyyy-MM-dd]");
            System.exit(2);
        }
        String type = args[0];
        String inputPath = args[1];
        String date = args.length >= 3 ? args[2] : DEFAULT_DATE;

        // 1. 加载 HBase 配置（集群上会自动读取 hbase-site.xml）
        Configuration conf = HBaseConfiguration.create();
        SimpleDateFormat sdf = new SimpleDateFormat("yyyy-MM-dd HH:mm:ss");
        String now = sdf.format(new Date());

        int success = 0;
        int fail = 0;

        // 2. 建立连接
        try (Connection connection = ConnectionFactory.createConnection(conf);
             Table table = connection.getTable(TableName.valueOf(TABLE_NAME))) {

            // 3. 读取统计结果文件（本地文件或 HDFS 文件）
            BufferedReader reader;
            if (inputPath.contains("://")) {
                org.apache.hadoop.fs.FileSystem fs =
                        org.apache.hadoop.fs.FileSystem.get(new URI(inputPath), conf);
                reader = new BufferedReader(new InputStreamReader(fs.open(new org.apache.hadoop.fs.Path(inputPath))));
            } else {
                reader = new BufferedReader(new InputStreamReader(
                        new java.io.FileInputStream(inputPath), "UTF-8"));
            }

            // 4. 逐行构造 Put 写入 HBase
            String line;
            while ((line = reader.readLine()) != null) {
                line = line.trim();
                if (line.isEmpty()) {
                    continue;
                }
                String[] kv = line.split("\\s+");
                if (kv.length < 2) {
                    fail++;
                    continue;
                }
                String dimValue = kv[0];
                String count = kv[1];
                // RowKey = 统计维度 + 维度值 + 日期，避免热点并支持按维度前缀 Scan
                String rowKey = type + "_" + dimValue + "_" + date;
                Put put = new Put(Bytes.toBytes(rowKey));
                put.addColumn(Bytes.toBytes(FAMILY), Bytes.toBytes("value"), Bytes.toBytes(count));
                put.addColumn(Bytes.toBytes(FAMILY), Bytes.toBytes("update_time"), Bytes.toBytes(now));
                try {
                    table.put(put);
                    success++;
                } catch (Exception e) {
                    fail++;
                    System.err.println("写入失败: " + rowKey + " -> " + e.getMessage());
                }
            }
            reader.close();
        }

        System.out.println("写入完成：成功 " + success + " 条，失败 " + fail + " 条");
    }
}

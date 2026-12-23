package com.coursedesign.loganalysis;

import org.apache.hadoop.conf.Configuration;
import org.apache.hadoop.fs.Path;
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.NullWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Job;
import org.apache.hadoop.mapreduce.Mapper;
import org.apache.hadoop.mapreduce.lib.input.FileInputFormat;
import org.apache.hadoop.mapreduce.lib.output.FileOutputFormat;

import java.io.IOException;

/**
 * MapReduce 作业一：日志清洗。
 *
 * 功能：读取 HDFS 原始日志，完成空行过滤、字段解析、残缺行跳过，
 *       输出规范化日志（6 列，空格分隔）到 HDFS，供后续 Hive 外部表映射。
 *
 * 输出格式：时间 状态码 请求路径 关键词 客户端IP 响应字节数
 *
 * 运行命令：
 *   hadoop jar log-analysis-1.0.jar com.coursedesign.loganalysis.LogCleanJob \
 *       /input/logs/2026-12-01/access.log /tmp/logproject/output/clean
 */
public class LogCleanJob {

    /** Mapper：逐行解析，过滤掉空行与非法行，输出规范化日志 */
    public static class CleanMapper extends Mapper<LongWritable, Text, NullWritable, Text> {
        private Text outValue = new Text();

        @Override
        protected void map(LongWritable key, Text value, Context context)
                throws IOException, InterruptedException {
            LogParser.LogRecord record = LogParser.parse(value.toString());
            if (record == null) {
                // 空行或残缺行，直接跳过（即"空行过滤"）
                context.getCounter("LogClean", "InvalidLines").increment(1);
                return;
            }
            // 重新拼接成规范化日志（统一字段顺序与分隔符）
            String cleanLine = String.format("%s %s %s %s %s %d",
                    record.time, record.status, record.path,
                    record.keyword, record.ip, record.bytes);
            outValue.set(cleanLine);
            context.write(NullWritable.get(), outValue);
            context.getCounter("LogClean", "ValidLines").increment(1);
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            System.err.println("用法: LogCleanJob <输入路径> <输出路径>");
            System.exit(2);
        }
        Configuration conf = new Configuration();
        Job job = Job.getInstance(conf, "LogClean");
        job.setJarByClass(LogCleanJob.class);

        job.setMapperClass(CleanMapper.class);
        // 本作业只有 Map 阶段，不需要 Reducer
        job.setNumReduceTasks(0);

        job.setOutputKeyClass(NullWritable.class);
        job.setOutputValueClass(Text.class);

        FileInputFormat.addInputPath(job, new Path(args[0]));
        FileOutputFormat.setOutputPath(job, new Path(args[1]));

        System.exit(job.waitForCompletion(true) ? 0 : 1);
    }
}

package com.coursedesign.loganalysis;

import org.apache.hadoop.conf.Configuration;
import org.apache.hadoop.fs.Path;
import org.apache.hadoop.io.IntWritable;
import org.apache.hadoop.io.LongWritable;
import org.apache.hadoop.io.Text;
import org.apache.hadoop.mapreduce.Job;
import org.apache.hadoop.mapreduce.Mapper;
import org.apache.hadoop.mapreduce.Reducer;
import org.apache.hadoop.mapreduce.lib.input.FileInputFormat;
import org.apache.hadoop.mapreduce.lib.output.FileOutputFormat;

import java.io.IOException;

/**
 * MapReduce 作业二：HTTP 状态码统计。
 *
 * 功能：统计每种状态码出现的次数，结果输出到 HDFS，格式：状态码\t次数。
 *       例如：200  71234
 *
 * 运行命令：
 *   hadoop jar log-analysis-1.0.jar com.coursedesign.loganalysis.StatusCountJob \
 *       /tmp/logproject/output/clean /tmp/logproject/output/status
 */
public class StatusCountJob {

    /** Mapper：解析日志，以状态码为 key 输出计数 1 */
    public static class StatusMapper extends Mapper<LongWritable, Text, Text, IntWritable> {
        private final IntWritable one = new IntWritable(1);
        private Text outKey = new Text();

        @Override
        protected void map(LongWritable key, Text value, Context context)
                throws IOException, InterruptedException {
            LogParser.LogRecord record = LogParser.parse(value.toString());
            if (record == null) {
                return; // 跳过空行与非法行
            }
            outKey.set(record.status);
            context.write(outKey, one);
        }
    }

    /** Reducer：对同一状态码的计数求和 */
    public static class StatusReducer extends Reducer<Text, IntWritable, Text, IntWritable> {
        private IntWritable result = new IntWritable();

        @Override
        protected void reduce(Text key, Iterable<IntWritable> values, Context context)
                throws IOException, InterruptedException {
            int sum = 0;
            for (IntWritable v : values) {
                sum += v.get();
            }
            result.set(sum);
            context.write(key, result);
        }
    }

    public static void main(String[] args) throws Exception {
        if (args.length < 2) {
            System.err.println("用法: StatusCountJob <输入路径> <输出路径>");
            System.exit(2);
        }
        Configuration conf = new Configuration();
        Job job = Job.getInstance(conf, "StatusCount");
        job.setJarByClass(StatusCountJob.class);

        job.setMapperClass(StatusMapper.class);
        job.setReducerClass(StatusReducer.class);
        job.setNumReduceTasks(1);

        job.setMapOutputKeyClass(Text.class);
        job.setMapOutputValueClass(IntWritable.class);
        job.setOutputKeyClass(Text.class);
        job.setOutputValueClass(IntWritable.class);

        FileInputFormat.addInputPath(job, new Path(args[0]));
        FileOutputFormat.setOutputPath(job, new Path(args[1]));

        System.exit(job.waitForCompletion(true) ? 0 : 1);
    }
}

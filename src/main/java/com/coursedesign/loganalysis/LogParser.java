package com.coursedesign.loganalysis;

/**
 * 日志解析工具类：把一行原始 Web 访问日志解析成结构化字段。
 *
 * 日志格式（空格分隔，共 6 列）：
 *   时间  状态码  请求路径  关键词  客户端IP  响应字节数
 *   2026-12-01T08:23:45  200  /api/search/hadoop  hadoop  192.168.1.10  256
 *
 * 设计要点：
 *   1. 空行、残缺行（字段数不足）直接判定为无效，由调用方跳过；
 *   2. 状态码做 HTTP 合法性校验（^[1-5]\d{2}$），非法值视为无效行；
 *   3. 所有解析逻辑集中在此类，Mapper 复用，保证清洗、统计口径一致。
 */
public final class LogParser {

    /** 字段个数：时间/状态码/路径/关键词/IP/字节数 */
    public static final int FIELD_COUNT = 6;

    private LogParser() {
    }

    /** 解析后的一条日志记录 */
    public static class LogRecord {
        public final String time;      // 完整时间 yyyy-MM-ddTHH:mm:ss
        public final String date;      // 日期 yyyy-MM-dd（时间前 10 位，用于分区）
        public final String status;    // 状态码
        public final String path;      // 请求路径
        public final String keyword;   // 关键词
        public final String ip;        // 客户端 IP
        public final long bytes;       // 响应字节数

        public LogRecord(String time, String status, String path,
                         String keyword, String ip, long bytes) {
            this.time = time;
            this.date = time != null && time.length() >= 10 ? time.substring(0, 10) : "";
            this.status = status;
            this.path = path;
            this.keyword = keyword;
            this.ip = ip;
            this.bytes = bytes;
        }
    }

    /**
     * 解析一行日志。
     *
     * @param line 原始日志行
     * @return LogRecord；若为空行/残缺行/字段非法则返回 null
     */
    public static LogRecord parse(String line) {
        // 1. 空行过滤
        if (line == null || line.trim().isEmpty()) {
            return null;
        }
        // 2. 按一个或多个空白字符切分
        String[] parts = line.trim().split("\\s+");
        // 3. 字段长度校验，跳过残缺行，避免数组越界
        if (parts.length < FIELD_COUNT) {
            return null;
        }
        String time = parts[0];
        String status = parts[1];
        String path = parts[2];
        String keyword = parts[3];
        String ip = parts[4];

        // 4. 状态码必须是合法的 HTTP 状态码（1xx~5xx，百位 1-5、后两位 0-9），否则视为无效
        if (!status.matches("^[1-5]\\d{2}$")) {
            return null;
        }
        // 5. 响应字节数必须是非负整数，否则视为无效
        long bytes;
        try {
            bytes = Long.parseLong(parts[5]);
            if (bytes < 0) {
                return null;
            }
        } catch (NumberFormatException e) {
            return null;
        }
        return new LogRecord(time, status, path, keyword, ip, bytes);
    }
}

/*
    Query-Performance-Analysis.sql

    Identifies expensive queries, missing indexes, and resource
    bottlenecks. Supports root cause analysis for performance
    incidents and ongoing optimization.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '========================================';
PRINT 'Performance Analysis - ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT '========================================';

-- 1. Top 20 Most Expensive Queries by CPU
PRINT '';
PRINT '-- Top 20 Queries by CPU Time --';

SELECT TOP 20
    qs.total_worker_time / 1000 AS TotalCPU_ms,
    qs.execution_count AS Executions,
    qs.total_worker_time / NULLIF(qs.execution_count, 0) / 1000 AS AvgCPU_ms,
    qs.total_logical_reads AS TotalReads,
    qs.total_logical_reads / NULLIF(qs.execution_count, 0) AS AvgReads,
    qs.total_elapsed_time / NULLIF(qs.execution_count, 0) / 1000 AS AvgDuration_ms,
    DB_NAME(st.dbid) AS DatabaseName,
    SUBSTRING(st.text, (qs.statement_start_offset/2)+1,
        ((CASE qs.statement_end_offset
            WHEN -1 THEN DATALENGTH(st.text)
            ELSE qs.statement_end_offset
        END - qs.statement_start_offset)/2) + 1) AS QueryText
FROM sys.dm_exec_query_stats qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
ORDER BY qs.total_worker_time DESC;

-- 2. Top 20 Queries by Logical Reads (I/O pressure)
PRINT '';
PRINT '-- Top 20 Queries by Logical Reads --';

SELECT TOP 20
    qs.total_logical_reads AS TotalReads,
    qs.execution_count AS Executions,
    qs.total_logical_reads / NULLIF(qs.execution_count, 0) AS AvgReads,
    qs.total_worker_time / NULLIF(qs.execution_count, 0) / 1000 AS AvgCPU_ms,
    DB_NAME(st.dbid) AS DatabaseName,
    SUBSTRING(st.text, (qs.statement_start_offset/2)+1,
        ((CASE qs.statement_end_offset
            WHEN -1 THEN DATALENGTH(st.text)
            ELSE qs.statement_end_offset
        END - qs.statement_start_offset)/2) + 1) AS QueryText
FROM sys.dm_exec_query_stats qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
ORDER BY qs.total_logical_reads DESC;

-- 3. Missing Index Recommendations
PRINT '';
PRINT '-- Missing Index Recommendations --';

SELECT TOP 20
    CAST(gs.avg_total_user_cost * gs.avg_user_impact * (gs.user_seeks + gs.user_scans) AS INT) AS ImpactScore,
    DB_NAME(id.database_id) AS DatabaseName,
    id.statement AS TableName,
    id.equality_columns AS EqualityColumns,
    id.inequality_columns AS InequalityColumns,
    id.included_columns AS IncludedColumns,
    gs.user_seeks AS Seeks,
    gs.user_scans AS Scans,
    CAST(gs.avg_total_user_cost AS DECIMAL(10,2)) AS AvgCost,
    CAST(gs.avg_user_impact AS DECIMAL(5,1)) AS AvgImpactPct
FROM sys.dm_db_missing_index_group_stats gs
INNER JOIN sys.dm_db_missing_index_groups ig ON gs.group_handle = ig.index_group_handle
INNER JOIN sys.dm_db_missing_index_details id ON ig.index_handle = id.index_handle
ORDER BY gs.avg_total_user_cost * gs.avg_user_impact * (gs.user_seeks + gs.user_scans) DESC;

-- 4. Wait Statistics (Top 10)
PRINT '';
PRINT '-- Top Wait Statistics --';

SELECT TOP 10
    wait_type AS WaitType,
    waiting_tasks_count AS WaitCount,
    wait_time_ms / 1000 AS WaitTimeSec,
    signal_wait_time_ms / 1000 AS SignalWaitSec,
    (wait_time_ms - signal_wait_time_ms) / 1000 AS ResourceWaitSec,
    CAST(100.0 * wait_time_ms / NULLIF(SUM(wait_time_ms) OVER(), 0) AS DECIMAL(5,1)) AS PctOfTotal
FROM sys.dm_os_wait_stats
WHERE wait_type NOT IN (
    'SLEEP_TASK', 'BROKER_TASK_STOP', 'BROKER_EVENTHANDLER',
    'CLR_SEMAPHORE', 'CLR_AUTO_EVENT', 'DISPATCHER_QUEUE_SEMAPHORE',
    'FT_IFTS_SCHEDULER_IDLE_WAIT', 'XE_DISPATCHER_WAIT',
    'SQLTRACE_BUFFER_FLUSH', 'WAITFOR', 'LAZYWRITER_SLEEP',
    'CHECKPOINT_QUEUE', 'REQUEST_FOR_DEADLOCK_SEARCH',
    'LOGMGR_QUEUE', 'ONDEMAND_TASK_QUEUE', 'HADR_FILESTREAM_IOMGR_IOCOMPLETION',
    'BROKER_TO_FLUSH', 'DIRTY_PAGE_POLL', 'SP_SERVER_DIAGNOSTICS_SLEEP'
)
AND waiting_tasks_count > 0
ORDER BY wait_time_ms DESC;

-- 5. Index Usage Summary (unused indexes consuming space)
PRINT '';
PRINT '-- Unused Indexes (Candidates for Removal) --';

SELECT TOP 20
    s.name + '.' + t.name AS TableName,
    i.name AS IndexName,
    i.type_desc AS IndexType,
    ius.user_seeks + ius.user_scans + ius.user_lookups AS TotalReads,
    ius.user_updates AS TotalWrites,
    ps.row_count AS RowCount,
    CAST(ps.reserved_page_count * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB
FROM sys.indexes i
INNER JOIN sys.tables t ON i.object_id = t.object_id
INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
LEFT JOIN sys.dm_db_index_usage_stats ius ON i.object_id = ius.object_id AND i.index_id = ius.index_id AND ius.database_id = DB_ID()
LEFT JOIN sys.dm_db_partition_stats ps ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE i.index_id > 1  -- Non-clustered only
  AND i.is_primary_key = 0
  AND i.is_unique = 0
  AND (ius.user_seeks + ius.user_scans + ius.user_lookups) = 0
  AND ius.user_updates > 0
ORDER BY ps.reserved_page_count DESC;

PRINT '';
PRINT '========================================';
PRINT 'Analysis Complete';
PRINT '========================================';

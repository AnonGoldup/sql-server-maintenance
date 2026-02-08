/*
    Database-HealthCheck.sql

    Comprehensive database health assessment covering:
    - Database status and configuration
    - File space utilization
    - Long-running queries and blocking
    - Error log entries
    - Job failure detection

    Designed for daily automated execution.
    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '========================================';
PRINT 'Database Health Check - ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT 'Server: ' + @@SERVERNAME;
PRINT '========================================';

-- 1. Database Status
PRINT '';
PRINT '-- Database Status --';

SELECT
    name AS DatabaseName,
    state_desc AS Status,
    recovery_model_desc AS RecoveryModel,
    compatibility_level AS CompatLevel,
    is_auto_shrink_on AS AutoShrink,
    is_auto_close_on AS AutoClose,
    page_verify_option_desc AS PageVerify
FROM sys.databases
WHERE database_id > 4
ORDER BY name;

-- 2. File Space Utilization
PRINT '';
PRINT '-- File Space Utilization --';

SELECT
    DB_NAME(database_id) AS DatabaseName,
    name AS FileName,
    type_desc AS FileType,
    size * 8.0 / 1024 AS SizeMB,
    FILEPROPERTY(name, 'SpaceUsed') * 8.0 / 1024 AS UsedMB,
    (size - FILEPROPERTY(name, 'SpaceUsed')) * 8.0 / 1024 AS FreeMB,
    CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) AS PctUsed,
    CASE
        WHEN CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) > 90 THEN 'CRITICAL'
        WHEN CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) > 80 THEN 'WARNING'
        ELSE 'OK'
    END AS Status
FROM sys.database_files
ORDER BY PctUsed DESC;

-- 3. Long-Running Queries (>30 seconds)
PRINT '';
PRINT '-- Long-Running Queries --';

SELECT TOP 10
    r.session_id AS SPID,
    r.status AS Status,
    r.command AS Command,
    DB_NAME(r.database_id) AS DatabaseName,
    r.wait_type AS WaitType,
    r.total_elapsed_time / 1000 AS ElapsedSec,
    r.cpu_time / 1000 AS CPUSec,
    r.reads AS LogicalReads,
    r.writes AS Writes,
    SUBSTRING(t.text, (r.statement_start_offset/2)+1,
        ((CASE r.statement_end_offset
            WHEN -1 THEN DATALENGTH(t.text)
            ELSE r.statement_end_offset
        END - r.statement_start_offset)/2) + 1) AS CurrentStatement
FROM sys.dm_exec_requests r
CROSS APPLY sys.dm_exec_sql_text(r.sql_handle) t
WHERE r.total_elapsed_time > 30000
  AND r.session_id != @@SPID
ORDER BY r.total_elapsed_time DESC;

-- 4. Blocking Chains
PRINT '';
PRINT '-- Active Blocking --';

SELECT
    blocked.session_id AS BlockedSPID,
    blocked.blocking_session_id AS BlockingSPID,
    DB_NAME(blocked.database_id) AS DatabaseName,
    blocked.wait_type,
    blocked.wait_time / 1000 AS WaitSec,
    blocker_text.text AS BlockingQuery,
    blocked_text.text AS BlockedQuery
FROM sys.dm_exec_requests blocked
INNER JOIN sys.dm_exec_requests blocker ON blocked.blocking_session_id = blocker.session_id
CROSS APPLY sys.dm_exec_sql_text(blocker.sql_handle) blocker_text
CROSS APPLY sys.dm_exec_sql_text(blocked.sql_handle) blocked_text
WHERE blocked.blocking_session_id > 0;

-- 5. Recent SQL Agent Job Failures (last 24 hours)
PRINT '';
PRINT '-- Failed SQL Agent Jobs (Last 24 Hours) --';

SELECT
    j.name AS JobName,
    h.step_name AS StepName,
    h.run_date,
    h.run_time,
    h.run_duration,
    h.message AS ErrorMessage
FROM msdb.dbo.sysjobhistory h
INNER JOIN msdb.dbo.sysjobs j ON h.job_id = j.job_id
WHERE h.run_status = 0  -- Failed
  AND msdb.dbo.agent_datetime(h.run_date, h.run_time) >= DATEADD(HOUR, -24, GETDATE())
ORDER BY h.run_date DESC, h.run_time DESC;

-- 6. Database Integrity Check Status
PRINT '';
PRINT '-- Last DBCC CHECKDB Dates --';

SELECT
    d.name AS DatabaseName,
    MAX(DATEDIFF(DAY, dbi.Value, GETDATE())) AS DaysSinceCheckDB,
    CASE
        WHEN MAX(DATEDIFF(DAY, dbi.Value, GETDATE())) > 7 THEN 'WARNING - Overdue'
        WHEN MAX(dbi.Value) IS NULL THEN 'CRITICAL - Never run'
        ELSE 'OK'
    END AS Status
FROM sys.databases d
CROSS APPLY (
    SELECT CAST(drs.last_known_good_result AS DATETIME) AS Value
    FROM sys.dm_db_index_physical_stats(d.database_id, NULL, NULL, NULL, NULL) drs
    WHERE drs.database_id = d.database_id
) dbi
WHERE d.database_id > 4
GROUP BY d.name
ORDER BY DaysSinceCheckDB DESC;

PRINT '';
PRINT '========================================';
PRINT 'Health Check Complete';
PRINT '========================================';

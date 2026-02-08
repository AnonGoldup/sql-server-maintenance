/*
    Monitor-TempDBContention.sql

    Diagnoses TempDB contention including page latch waits,
    file sizing imbalance, and version store pressure.
    Provides recommendations for resolution.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '========================================';
PRINT 'TempDB Contention Analysis';
PRINT '========================================';

-- 1. TempDB file configuration
PRINT '';
PRINT '-- TempDB File Configuration --';

SELECT
    file_id,
    name AS LogicalName,
    type_desc AS FileType,
    physical_name AS Path,
    CAST(size * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB,
    CASE
        WHEN growth = 0 THEN 'Disabled'
        WHEN is_percent_growth = 1 THEN CAST(growth AS VARCHAR(10)) + '%'
        ELSE CAST(growth * 8 / 1024 AS VARCHAR(20)) + ' MB'
    END AS Growth
FROM tempdb.sys.database_files
ORDER BY type, file_id;

-- Check for equal file sizes
DECLARE @MinSize BIGINT, @MaxSize BIGINT, @FileCount INT;
SELECT
    @MinSize = MIN(size),
    @MaxSize = MAX(size),
    @FileCount = COUNT(*)
FROM tempdb.sys.database_files
WHERE type = 0;

IF @MinSize != @MaxSize
    PRINT 'WARNING: TempDB data files are not equally sized. This causes uneven round-robin allocation.';
ELSE
    PRINT 'OK: All ' + CAST(@FileCount AS VARCHAR) + ' TempDB data files are equally sized.';

-- 2. Page latch contention
PRINT '';
PRINT '-- TempDB Page Latch Waits --';

SELECT
    wait_type,
    waiting_tasks_count AS WaitCount,
    wait_time_ms / 1000 AS WaitTimeSec,
    signal_wait_time_ms / 1000 AS SignalWaitSec,
    (wait_time_ms - signal_wait_time_ms) / 1000 AS ResourceWaitSec
FROM sys.dm_os_wait_stats
WHERE wait_type IN ('PAGELATCH_UP', 'PAGELATCH_EX', 'PAGELATCH_SH')
  AND waiting_tasks_count > 0
ORDER BY wait_time_ms DESC;

-- 3. TempDB space usage
PRINT '';
PRINT '-- TempDB Space Usage --';

SELECT
    SUM(user_object_reserved_page_count) * 8 / 1024 AS UserObjectsMB,
    SUM(internal_object_reserved_page_count) * 8 / 1024 AS InternalObjectsMB,
    SUM(version_store_reserved_page_count) * 8 / 1024 AS VersionStoreMB,
    SUM(unallocated_extent_page_count) * 8 / 1024 AS FreeMB
FROM sys.dm_db_file_space_usage;

-- 4. Sessions using TempDB
PRINT '';
PRINT '-- Top TempDB Consumers by Session --';

SELECT TOP 10
    ss.session_id,
    ss.login_name,
    ss.host_name,
    ss.program_name,
    (tsu.user_objects_alloc_page_count - tsu.user_objects_dealloc_page_count) * 8 / 1024 AS UserObjectsMB,
    (tsu.internal_objects_alloc_page_count - tsu.internal_objects_dealloc_page_count) * 8 / 1024 AS InternalObjectsMB,
    st.text AS CurrentQuery
FROM sys.dm_db_session_space_usage tsu
INNER JOIN sys.dm_exec_sessions ss ON tsu.session_id = ss.session_id
LEFT JOIN sys.dm_exec_requests r ON ss.session_id = r.session_id
OUTER APPLY sys.dm_exec_sql_text(r.sql_handle) st
WHERE tsu.user_objects_alloc_page_count + tsu.internal_objects_alloc_page_count > 0
ORDER BY (tsu.user_objects_alloc_page_count + tsu.internal_objects_alloc_page_count) DESC;

-- 5. Recommendations
PRINT '';
PRINT '-- Recommendations --';

DECLARE @LogicalCPUs INT;
SELECT @LogicalCPUs = cpu_count FROM sys.dm_os_sys_info;

IF @FileCount < CASE WHEN @LogicalCPUs <= 8 THEN @LogicalCPUs ELSE 8 END
    PRINT 'Add more TempDB data files. Current: ' + CAST(@FileCount AS VARCHAR) +
          ', Recommended: ' + CAST(CASE WHEN @LogicalCPUs <= 8 THEN @LogicalCPUs ELSE 8 END AS VARCHAR);
ELSE
    PRINT 'TempDB file count is adequate (' + CAST(@FileCount AS VARCHAR) + ' files).';

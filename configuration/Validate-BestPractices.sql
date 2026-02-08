/*
    Validate-BestPractices.sql

    Checks SQL Server instance configuration against
    established best practices. Reports deviations
    with recommended values and fix scripts.

    SQL Server 2016+
*/

SET NOCOUNT ON;

IF OBJECT_ID('tempdb..#BestPractices') IS NOT NULL DROP TABLE #BestPractices;
CREATE TABLE #BestPractices (
    Category NVARCHAR(50),
    CheckName NVARCHAR(200),
    CurrentValue NVARCHAR(100),
    RecommendedValue NVARCHAR(100),
    Status NVARCHAR(20),
    FixScript NVARCHAR(MAX)
);

-- 1. Max Server Memory
DECLARE @TotalMemoryMB INT;
DECLARE @MaxMemory INT;
SELECT @TotalMemoryMB = total_physical_memory_kb / 1024 FROM sys.dm_os_sys_memory;
SELECT @MaxMemory = CAST(value_in_use AS INT) FROM sys.configurations WHERE name = 'max server memory (MB)';

INSERT INTO #BestPractices
SELECT 'Memory', 'Max Server Memory',
    CAST(@MaxMemory AS VARCHAR) + ' MB',
    CASE WHEN @MaxMemory = 2147483647 THEN CAST(@TotalMemoryMB - 4096 AS VARCHAR) + ' MB (leave 4GB for OS)'
         ELSE 'Current is OK' END,
    CASE WHEN @MaxMemory = 2147483647 THEN 'FAIL' ELSE 'PASS' END,
    CASE WHEN @MaxMemory = 2147483647
         THEN 'EXEC sp_configure ''max server memory (MB)'', ' + CAST(@TotalMemoryMB - 4096 AS VARCHAR) + '; RECONFIGURE;'
         ELSE NULL END;

-- 2. MAXDOP
DECLARE @MAXDOP INT;
SELECT @MAXDOP = CAST(value_in_use AS INT) FROM sys.configurations WHERE name = 'max degree of parallelism';

INSERT INTO #BestPractices
SELECT 'Parallelism', 'MAXDOP',
    CAST(@MAXDOP AS VARCHAR),
    'Non-zero (typically 4-8)',
    CASE WHEN @MAXDOP = 0 THEN 'FAIL' ELSE 'PASS' END,
    CASE WHEN @MAXDOP = 0 THEN 'EXEC sp_configure ''max degree of parallelism'', 8; RECONFIGURE;' ELSE NULL END;

-- 3. Cost Threshold for Parallelism
DECLARE @CostThreshold INT;
SELECT @CostThreshold = CAST(value_in_use AS INT) FROM sys.configurations WHERE name = 'cost threshold for parallelism';

INSERT INTO #BestPractices
SELECT 'Parallelism', 'Cost Threshold for Parallelism',
    CAST(@CostThreshold AS VARCHAR),
    '25-50 (default 5 is too low)',
    CASE WHEN @CostThreshold <= 5 THEN 'FAIL' ELSE 'PASS' END,
    CASE WHEN @CostThreshold <= 5 THEN 'EXEC sp_configure ''cost threshold for parallelism'', 50; RECONFIGURE;' ELSE NULL END;

-- 4. Instant File Initialization
DECLARE @IFI INT = 0;
BEGIN TRY
    IF EXISTS (SELECT 1 FROM sys.dm_server_services WHERE instant_file_initialization_enabled = 'Y' AND servicename LIKE 'SQL Server%')
        SET @IFI = 1;
END TRY
BEGIN CATCH
    SET @IFI = -1;  -- Cannot determine
END CATCH;

INSERT INTO #BestPractices
SELECT 'Storage', 'Instant File Initialization',
    CASE @IFI WHEN 1 THEN 'Enabled' WHEN 0 THEN 'Disabled' ELSE 'Unknown' END,
    'Enabled',
    CASE WHEN @IFI = 1 THEN 'PASS' WHEN @IFI = 0 THEN 'FAIL' ELSE 'UNKNOWN' END,
    CASE WHEN @IFI = 0 THEN 'Grant SE_MANAGE_VOLUME_NAME to SQL Server service account' ELSE NULL END;

-- 5. TempDB file count
DECLARE @TempDBFiles INT;
SELECT @TempDBFiles = COUNT(*) FROM tempdb.sys.database_files WHERE type = 0;
DECLARE @LogicalCPUs INT;
SELECT @LogicalCPUs = cpu_count FROM sys.dm_os_sys_info;

INSERT INTO #BestPractices
SELECT 'TempDB', 'TempDB Data Files',
    CAST(@TempDBFiles AS VARCHAR),
    CASE WHEN @LogicalCPUs <= 8 THEN CAST(@LogicalCPUs AS VARCHAR) + ' (match CPU count)'
         ELSE '8 (cap at 8 for ' + CAST(@LogicalCPUs AS VARCHAR) + ' CPUs)' END,
    CASE WHEN @TempDBFiles >= CASE WHEN @LogicalCPUs <= 8 THEN @LogicalCPUs ELSE 8 END THEN 'PASS' ELSE 'FAIL' END,
    NULL;

-- 6. Auto-shrink (any database)
INSERT INTO #BestPractices
SELECT 'Database Settings', 'Auto-Shrink on ' + name,
    'Enabled',
    'Disabled',
    'FAIL',
    'ALTER DATABASE ' + QUOTENAME(name) + ' SET AUTO_SHRINK OFF;'
FROM sys.databases
WHERE is_auto_shrink_on = 1;

-- 7. Auto-close (any database)
INSERT INTO #BestPractices
SELECT 'Database Settings', 'Auto-Close on ' + name,
    'Enabled',
    'Disabled',
    'FAIL',
    'ALTER DATABASE ' + QUOTENAME(name) + ' SET AUTO_CLOSE OFF;'
FROM sys.databases
WHERE is_auto_close_on = 1;

-- 8. Page Verify not CHECKSUM
INSERT INTO #BestPractices
SELECT 'Database Settings', 'Page Verify on ' + name,
    page_verify_option_desc,
    'CHECKSUM',
    'FAIL',
    'ALTER DATABASE ' + QUOTENAME(name) + ' SET PAGE_VERIFY CHECKSUM;'
FROM sys.databases
WHERE page_verify_option_desc != 'CHECKSUM'
  AND database_id > 4;

-- 9. Backup compression default
DECLARE @BackupCompression INT;
SELECT @BackupCompression = CAST(value_in_use AS INT) FROM sys.configurations WHERE name = 'backup compression default';

INSERT INTO #BestPractices
SELECT 'Backup', 'Backup Compression Default',
    CASE @BackupCompression WHEN 1 THEN 'Enabled' ELSE 'Disabled' END,
    'Enabled',
    CASE @BackupCompression WHEN 1 THEN 'PASS' ELSE 'FAIL' END,
    CASE @BackupCompression WHEN 0 THEN 'EXEC sp_configure ''backup compression default'', 1; RECONFIGURE;' ELSE NULL END;

-- 10. Remote Admin Connection
DECLARE @DAC INT;
SELECT @DAC = CAST(value_in_use AS INT) FROM sys.configurations WHERE name = 'remote admin connections';

INSERT INTO #BestPractices
SELECT 'Administration', 'Remote DAC (Dedicated Admin Connection)',
    CASE @DAC WHEN 1 THEN 'Enabled' ELSE 'Disabled' END,
    'Enabled',
    CASE @DAC WHEN 1 THEN 'PASS' ELSE 'FAIL' END,
    CASE @DAC WHEN 0 THEN 'EXEC sp_configure ''remote admin connections'', 1; RECONFIGURE;' ELSE NULL END;

-- Output
PRINT '========================================';
PRINT 'Best Practice Validation Report';
PRINT '========================================';
PRINT '';

SELECT Category, CheckName, CurrentValue, RecommendedValue, Status
FROM #BestPractices
ORDER BY
    CASE Status WHEN 'FAIL' THEN 1 WHEN 'UNKNOWN' THEN 2 ELSE 3 END,
    Category, CheckName;

-- Fix scripts for failures
PRINT '';
PRINT '-- Fix Scripts for Failed Checks --';

SELECT CheckName, FixScript
FROM #BestPractices
WHERE Status = 'FAIL' AND FixScript IS NOT NULL
ORDER BY Category, CheckName;

-- Summary
PRINT '';
SELECT
    Status,
    COUNT(*) AS CheckCount
FROM #BestPractices
GROUP BY Status;

DROP TABLE #BestPractices;

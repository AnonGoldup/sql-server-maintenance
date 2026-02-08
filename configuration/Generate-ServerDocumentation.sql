/*
    Generate-ServerDocumentation.sql

    Generates a comprehensive configuration snapshot of
    the SQL Server instance for documentation and
    disaster recovery purposes.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '================================================================';
PRINT 'SQL Server Configuration Documentation';
PRINT 'Server: ' + @@SERVERNAME;
PRINT 'Generated: ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT '================================================================';

-- 1. Server Info
PRINT '';
PRINT '-- Server Information --';

SELECT
    @@SERVERNAME AS ServerName,
    SERVERPROPERTY('ProductVersion') AS ProductVersion,
    SERVERPROPERTY('ProductLevel') AS ProductLevel,
    SERVERPROPERTY('Edition') AS Edition,
    SERVERPROPERTY('EngineEdition') AS EngineEdition,
    SERVERPROPERTY('Collation') AS ServerCollation,
    SERVERPROPERTY('IsClustered') AS IsClustered,
    SERVERPROPERTY('IsHadrEnabled') AS IsAlwaysOnEnabled,
    si.cpu_count AS LogicalCPUs,
    si.hyperthread_ratio AS HyperthreadRatio,
    si.physical_memory_kb / 1024 AS PhysicalMemoryMB,
    si.sqlserver_start_time AS LastRestart,
    DATEDIFF(DAY, si.sqlserver_start_time, GETDATE()) AS UptimeDays
FROM sys.dm_os_sys_info si;

-- 2. Non-default configuration settings
PRINT '';
PRINT '-- Non-Default Configuration Settings --';

SELECT
    name AS Setting,
    CAST(value AS VARCHAR(50)) AS ConfiguredValue,
    CAST(value_in_use AS VARCHAR(50)) AS RunningValue,
    description
FROM sys.configurations
WHERE value != 0 OR value_in_use != 0
ORDER BY name;

-- 3. Database inventory
PRINT '';
PRINT '-- Database Inventory --';

SELECT
    d.name AS DatabaseName,
    d.database_id,
    d.state_desc AS Status,
    d.recovery_model_desc AS RecoveryModel,
    d.compatibility_level AS CompatLevel,
    d.collation_name AS Collation,
    d.page_verify_option_desc AS PageVerify,
    d.is_auto_shrink_on AS AutoShrink,
    d.is_read_only AS ReadOnly,
    CAST(SUM(mf.size) * 8.0 / 1024 AS DECIMAL(10,2)) AS TotalSizeMB,
    d.create_date AS CreatedDate
FROM sys.databases d
INNER JOIN sys.master_files mf ON d.database_id = mf.database_id
WHERE d.database_id > 4
GROUP BY d.name, d.database_id, d.state_desc, d.recovery_model_desc,
    d.compatibility_level, d.collation_name, d.page_verify_option_desc,
    d.is_auto_shrink_on, d.is_read_only, d.create_date
ORDER BY d.name;

-- 4. File layout
PRINT '';
PRINT '-- Database File Layout --';

SELECT
    DB_NAME(database_id) AS DatabaseName,
    name AS LogicalName,
    type_desc AS FileType,
    physical_name AS PhysicalPath,
    CAST(size * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB,
    CASE max_size
        WHEN -1 THEN 'Unlimited'
        WHEN 0 THEN 'No Growth'
        ELSE CAST(CAST(max_size * 8.0 / 1024 AS DECIMAL(10,2)) AS VARCHAR(20)) + ' MB'
    END AS MaxSize,
    CASE
        WHEN growth = 0 THEN 'Disabled'
        WHEN is_percent_growth = 1 THEN CAST(growth AS VARCHAR(10)) + '%'
        ELSE CAST(CAST(growth * 8.0 / 1024 AS DECIMAL(10,2)) AS VARCHAR(20)) + ' MB'
    END AS Growth
FROM sys.master_files
ORDER BY database_id, type, file_id;

-- 5. Server logins
PRINT '';
PRINT '-- Server Logins --';

SELECT
    name AS LoginName,
    type_desc AS LoginType,
    is_disabled AS Disabled,
    create_date AS Created,
    modify_date AS Modified,
    default_database_name AS DefaultDB
FROM sys.server_principals
WHERE type IN ('S', 'U', 'G')
  AND name NOT LIKE '##%'
  AND name NOT IN ('sa', 'NT AUTHORITY\SYSTEM', 'NT SERVICE\MSSQLSERVER', 'NT SERVICE\SQLSERVERAGENT')
ORDER BY name;

-- 6. SQL Agent Jobs
PRINT '';
PRINT '-- SQL Agent Jobs --';

SELECT
    j.name AS JobName,
    j.enabled AS Enabled,
    SUSER_SNAME(j.owner_sid) AS Owner,
    j.date_created AS Created,
    j.date_modified AS Modified,
    CASE
        WHEN sch.name IS NOT NULL THEN sch.name
        ELSE '(No schedule)'
    END AS Schedule
FROM msdb.dbo.sysjobs j
LEFT JOIN msdb.dbo.sysjobschedules js ON j.job_id = js.job_id
LEFT JOIN msdb.dbo.sysschedules sch ON js.schedule_id = sch.schedule_id
ORDER BY j.name;

-- 7. Linked Servers
PRINT '';
PRINT '-- Linked Servers --';

SELECT
    name AS LinkedServerName,
    product,
    provider,
    data_source AS DataSource,
    is_remote_login_enabled AS RemoteLogin,
    is_rpc_out_enabled AS RPCOut
FROM sys.servers
WHERE is_linked = 1
ORDER BY name;

-- 8. Trace Flags
PRINT '';
PRINT '-- Active Trace Flags --';

DBCC TRACESTATUS(-1);

PRINT '';
PRINT '================================================================';
PRINT 'Documentation Complete';
PRINT '================================================================';

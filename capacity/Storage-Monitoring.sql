/*
    Storage-Monitoring.sql

    Monitors database storage utilization and growth trends.
    Tracks file sizes over time and forecasts when thresholds
    will be reached. Supports capacity planning decisions.

    SQL Server 2016+
*/

SET NOCOUNT ON;

-- Create tracking table if it doesn't exist
IF NOT EXISTS (SELECT 1 FROM sys.objects WHERE object_id = OBJECT_ID('dbo.DBA_StorageHistory') AND type = 'U')
BEGIN
    CREATE TABLE dbo.DBA_StorageHistory (
        SnapshotID INT IDENTITY(1,1) PRIMARY KEY,
        SnapshotDate DATETIME2 DEFAULT SYSDATETIME(),
        DatabaseName NVARCHAR(128),
        FileType NVARCHAR(10),
        SizeMB DECIMAL(18,2),
        UsedMB DECIMAL(18,2),
        FreeMB DECIMAL(18,2),
        PctUsed DECIMAL(5,1)
    );
END;

-- Capture current snapshot
INSERT INTO dbo.DBA_StorageHistory (DatabaseName, FileType, SizeMB, UsedMB, FreeMB, PctUsed)
SELECT
    DB_NAME() AS DatabaseName,
    type_desc AS FileType,
    size * 8.0 / 1024 AS SizeMB,
    FILEPROPERTY(name, 'SpaceUsed') * 8.0 / 1024 AS UsedMB,
    (size - FILEPROPERTY(name, 'SpaceUsed')) * 8.0 / 1024 AS FreeMB,
    CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) AS PctUsed
FROM sys.database_files;

PRINT 'Storage snapshot captured: ' + CONVERT(VARCHAR, GETDATE(), 120);

-- Current utilization summary
PRINT '';
PRINT '-- Current Storage Utilization --';

SELECT
    DB_NAME(database_id) AS DatabaseName,
    type_desc AS FileType,
    name AS LogicalName,
    physical_name AS PhysicalPath,
    CAST(size * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB,
    CAST(FILEPROPERTY(name, 'SpaceUsed') * 8.0 / 1024 AS DECIMAL(10,2)) AS UsedMB,
    CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) AS PctUsed,
    CASE max_size
        WHEN -1 THEN 'Unlimited'
        WHEN 0 THEN 'No Growth'
        ELSE CAST(CAST(max_size * 8.0 / 1024 AS DECIMAL(10,2)) AS VARCHAR(20)) + ' MB'
    END AS MaxSize,
    CASE
        WHEN growth = 0 THEN 'Disabled'
        WHEN is_percent_growth = 1 THEN CAST(growth AS VARCHAR(10)) + '%'
        ELSE CAST(CAST(growth * 8.0 / 1024 AS DECIMAL(10,2)) AS VARCHAR(20)) + ' MB'
    END AS GrowthSetting
FROM sys.database_files
ORDER BY type_desc, name;

-- Growth trend (last 30 days)
PRINT '';
PRINT '-- Storage Growth Trend (Last 30 Days) --';

SELECT
    DatabaseName,
    FileType,
    MIN(SizeMB) AS SizeMB_Start,
    MAX(SizeMB) AS SizeMB_End,
    MAX(SizeMB) - MIN(SizeMB) AS GrowthMB,
    CASE
        WHEN MIN(SizeMB) > 0
        THEN CAST((MAX(SizeMB) - MIN(SizeMB)) * 100.0 / MIN(SizeMB) AS DECIMAL(5,1))
        ELSE 0
    END AS GrowthPct,
    COUNT(*) AS Snapshots
FROM dbo.DBA_StorageHistory
WHERE SnapshotDate >= DATEADD(DAY, -30, GETDATE())
GROUP BY DatabaseName, FileType
ORDER BY GrowthMB DESC;

-- Databases approaching capacity (>80% used)
PRINT '';
PRINT '-- Capacity Alerts --';

SELECT
    DB_NAME(database_id) AS DatabaseName,
    name AS FileName,
    CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) AS PctUsed,
    CAST((size - FILEPROPERTY(name, 'SpaceUsed')) * 8.0 / 1024 AS DECIMAL(10,2)) AS FreeSpaceMB,
    CASE
        WHEN CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) > 95 THEN 'CRITICAL'
        WHEN CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) > 90 THEN 'HIGH'
        WHEN CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) > 80 THEN 'WARNING'
    END AS Severity
FROM sys.database_files
WHERE CAST(FILEPROPERTY(name, 'SpaceUsed') * 100.0 / NULLIF(size, 0) AS DECIMAL(5,1)) > 80
ORDER BY PctUsed DESC;

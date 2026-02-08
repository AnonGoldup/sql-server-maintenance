/*
    Rebuild-FragmentedIndexes.sql

    Identifies and maintains indexes based on fragmentation level:
    - 5-30% fragmentation: REORGANIZE
    - >30% fragmentation: REBUILD

    Logs all actions to DBA_MaintenanceLog for audit compliance.
    Safe for production use during maintenance windows.

    SQL Server 2016+
*/

SET NOCOUNT ON;

-- Configuration
DECLARE @ReorgThreshold FLOAT = 5.0;
DECLARE @RebuildThreshold FLOAT = 30.0;
DECLARE @MinPageCount INT = 1000;  -- Skip small indexes
DECLARE @LogTable NVARCHAR(128) = 'dbo.DBA_MaintenanceLog';

-- Ensure logging table exists
IF NOT EXISTS (SELECT 1 FROM sys.objects WHERE object_id = OBJECT_ID(@LogTable) AND type = 'U')
BEGIN
    CREATE TABLE dbo.DBA_MaintenanceLog (
        LogID INT IDENTITY(1,1) PRIMARY KEY,
        ExecutionDate DATETIME2 DEFAULT SYSDATETIME(),
        DatabaseName NVARCHAR(128),
        SchemaName NVARCHAR(128),
        TableName NVARCHAR(128),
        IndexName NVARCHAR(128),
        ActionTaken NVARCHAR(50),
        FragmentationBefore FLOAT,
        PageCount BIGINT,
        DurationMs INT,
        Status NVARCHAR(20),
        ErrorMessage NVARCHAR(MAX)
    );
END;

-- Find and maintain fragmented indexes
DECLARE @SQL NVARCHAR(MAX);
DECLARE @SchemaName NVARCHAR(128);
DECLARE @TableName NVARCHAR(128);
DECLARE @IndexName NVARCHAR(128);
DECLARE @Fragmentation FLOAT;
DECLARE @Pages BIGINT;
DECLARE @Action NVARCHAR(50);
DECLARE @StartTime DATETIME2;
DECLARE @Duration INT;

DECLARE index_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT
        s.name AS SchemaName,
        t.name AS TableName,
        i.name AS IndexName,
        ips.avg_fragmentation_in_percent,
        ips.page_count
    FROM sys.dm_db_index_physical_stats(DB_ID(), NULL, NULL, NULL, 'LIMITED') ips
    INNER JOIN sys.tables t ON ips.object_id = t.object_id
    INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
    INNER JOIN sys.indexes i ON ips.object_id = i.object_id AND ips.index_id = i.index_id
    WHERE ips.avg_fragmentation_in_percent > @ReorgThreshold
      AND ips.page_count > @MinPageCount
      AND i.name IS NOT NULL
      AND ips.index_id > 0
    ORDER BY ips.avg_fragmentation_in_percent DESC;

OPEN index_cursor;
FETCH NEXT FROM index_cursor INTO @SchemaName, @TableName, @IndexName, @Fragmentation, @Pages;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @StartTime = SYSDATETIME();

    BEGIN TRY
        IF @Fragmentation > @RebuildThreshold
        BEGIN
            SET @Action = 'REBUILD';
            SET @SQL = 'ALTER INDEX ' + QUOTENAME(@IndexName)
                     + ' ON ' + QUOTENAME(@SchemaName) + '.' + QUOTENAME(@TableName)
                     + ' REBUILD WITH (ONLINE = OFF, SORT_IN_TEMPDB = ON)';
        END
        ELSE
        BEGIN
            SET @Action = 'REORGANIZE';
            SET @SQL = 'ALTER INDEX ' + QUOTENAME(@IndexName)
                     + ' ON ' + QUOTENAME(@SchemaName) + '.' + QUOTENAME(@TableName)
                     + ' REORGANIZE';
        END;

        EXEC sp_executesql @SQL;
        SET @Duration = DATEDIFF(MILLISECOND, @StartTime, SYSDATETIME());

        INSERT INTO dbo.DBA_MaintenanceLog
            (DatabaseName, SchemaName, TableName, IndexName, ActionTaken, FragmentationBefore, PageCount, DurationMs, Status)
        VALUES
            (DB_NAME(), @SchemaName, @TableName, @IndexName, @Action, @Fragmentation, @Pages, @Duration, 'SUCCESS');

        PRINT @Action + ': ' + @SchemaName + '.' + @TableName + '.' + @IndexName
              + ' (Frag: ' + CAST(@Fragmentation AS VARCHAR(10)) + '%, '
              + CAST(@Duration AS VARCHAR(10)) + 'ms)';
    END TRY
    BEGIN CATCH
        SET @Duration = DATEDIFF(MILLISECOND, @StartTime, SYSDATETIME());

        INSERT INTO dbo.DBA_MaintenanceLog
            (DatabaseName, SchemaName, TableName, IndexName, ActionTaken, FragmentationBefore, PageCount, DurationMs, Status, ErrorMessage)
        VALUES
            (DB_NAME(), @SchemaName, @TableName, @IndexName, @Action, @Fragmentation, @Pages, @Duration, 'ERROR', ERROR_MESSAGE());

        PRINT 'ERROR on ' + @SchemaName + '.' + @TableName + '.' + @IndexName + ': ' + ERROR_MESSAGE();
    END CATCH;

    FETCH NEXT FROM index_cursor INTO @SchemaName, @TableName, @IndexName, @Fragmentation, @Pages;
END;

CLOSE index_cursor;
DEALLOCATE index_cursor;

-- Summary
SELECT
    ActionTaken,
    COUNT(*) AS IndexCount,
    AVG(FragmentationBefore) AS AvgFragBefore,
    SUM(DurationMs) AS TotalDurationMs,
    SUM(CASE WHEN Status = 'ERROR' THEN 1 ELSE 0 END) AS Errors
FROM dbo.DBA_MaintenanceLog
WHERE ExecutionDate >= CAST(GETDATE() AS DATE)
GROUP BY ActionTaken;

/*
    Update-OutdatedStatistics.sql

    Updates statistics on tables where row modification counters
    exceed configurable thresholds. Targets tables most likely
    to benefit from updated statistics.

    SQL Server 2016+
*/

SET NOCOUNT ON;

DECLARE @ModificationThreshold INT = 500;  -- Minimum row changes to trigger update
DECLARE @UseFullScan BIT = 0;              -- 1 = FULLSCAN, 0 = default sampling

DECLARE @SchemaName NVARCHAR(128);
DECLARE @TableName NVARCHAR(128);
DECLARE @StatsName NVARCHAR(128);
DECLARE @RowMods BIGINT;
DECLARE @SQL NVARCHAR(MAX);
DECLARE @UpdateCount INT = 0;

PRINT 'Statistics Update - ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT '----------------------------------------';

DECLARE stats_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT
        s.name AS SchemaName,
        t.name AS TableName,
        st.name AS StatsName,
        sp.modification_counter AS RowModifications
    FROM sys.stats st
    INNER JOIN sys.tables t ON st.object_id = t.object_id
    INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
    CROSS APPLY sys.dm_db_stats_properties(st.object_id, st.stats_id) sp
    WHERE sp.modification_counter > @ModificationThreshold
    ORDER BY sp.modification_counter DESC;

OPEN stats_cursor;
FETCH NEXT FROM stats_cursor INTO @SchemaName, @TableName, @StatsName, @RowMods;

WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRY
        IF @UseFullScan = 1
            SET @SQL = 'UPDATE STATISTICS ' + QUOTENAME(@SchemaName) + '.' + QUOTENAME(@TableName)
                     + ' ' + QUOTENAME(@StatsName) + ' WITH FULLSCAN';
        ELSE
            SET @SQL = 'UPDATE STATISTICS ' + QUOTENAME(@SchemaName) + '.' + QUOTENAME(@TableName)
                     + ' ' + QUOTENAME(@StatsName);

        EXEC sp_executesql @SQL;
        SET @UpdateCount = @UpdateCount + 1;

        PRINT 'Updated: ' + @SchemaName + '.' + @TableName + '.' + @StatsName
              + ' (Modifications: ' + CAST(@RowMods AS VARCHAR(20)) + ')';
    END TRY
    BEGIN CATCH
        PRINT 'ERROR: ' + @SchemaName + '.' + @TableName + '.' + @StatsName
              + ' - ' + ERROR_MESSAGE();
    END CATCH;

    FETCH NEXT FROM stats_cursor INTO @SchemaName, @TableName, @StatsName, @RowMods;
END;

CLOSE stats_cursor;
DEALLOCATE stats_cursor;

PRINT '----------------------------------------';
PRINT 'Statistics updated: ' + CAST(@UpdateCount AS VARCHAR(10));

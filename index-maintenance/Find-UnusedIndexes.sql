/*
    Find-UnusedIndexes.sql

    Identifies indexes with zero reads but ongoing write
    overhead. These indexes consume disk space and slow
    down INSERT/UPDATE/DELETE operations without providing
    any query benefit.

    Note: Usage stats reset on service restart. Only
    trust results after sufficient uptime.

    SQL Server 2016+
*/

SET NOCOUNT ON;

-- Check uptime first
SELECT
    DATEDIFF(DAY, sqlserver_start_time, GETDATE()) AS UptimeDays,
    sqlserver_start_time AS LastRestart
FROM sys.dm_os_sys_info;

PRINT '';
PRINT '-- Unused Indexes (0 reads since last restart) --';
PRINT '';

SELECT
    s.name + '.' + t.name AS TableName,
    i.name AS IndexName,
    i.type_desc AS IndexType,
    ISNULL(ius.user_seeks, 0) AS Seeks,
    ISNULL(ius.user_scans, 0) AS Scans,
    ISNULL(ius.user_lookups, 0) AS Lookups,
    ISNULL(ius.user_updates, 0) AS Writes,
    ps.row_count AS RowCount,
    CAST(ps.reserved_page_count * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB,
    CASE
        WHEN CAST(ps.reserved_page_count * 8.0 / 1024 AS DECIMAL(10,2)) > 100 THEN 'HIGH - Large unused index'
        WHEN ISNULL(ius.user_updates, 0) > 10000 THEN 'HIGH - Heavy write overhead'
        ELSE 'MEDIUM'
    END AS Priority,
    'DROP INDEX ' + QUOTENAME(i.name) + ' ON ' + QUOTENAME(s.name) + '.' + QUOTENAME(t.name) + ';' AS DropScript
FROM sys.indexes i
INNER JOIN sys.tables t ON i.object_id = t.object_id
INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
LEFT JOIN sys.dm_db_index_usage_stats ius
    ON i.object_id = ius.object_id AND i.index_id = ius.index_id AND ius.database_id = DB_ID()
LEFT JOIN sys.dm_db_partition_stats ps
    ON i.object_id = ps.object_id AND i.index_id = ps.index_id
WHERE i.index_id > 1
  AND i.is_primary_key = 0
  AND i.is_unique_constraint = 0
  AND i.is_unique = 0
  AND (ISNULL(ius.user_seeks, 0) + ISNULL(ius.user_scans, 0) + ISNULL(ius.user_lookups, 0)) = 0
ORDER BY ps.reserved_page_count DESC;

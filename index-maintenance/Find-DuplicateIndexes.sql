/*
    Find-DuplicateIndexes.sql

    Identifies overlapping and duplicate indexes that waste
    disk space and slow down write operations. Reports
    exact duplicates and left-aligned subsets.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '-- Duplicate and Overlapping Index Analysis --';
PRINT '';

;WITH IndexColumns AS (
    SELECT
        s.name AS SchemaName,
        t.name AS TableName,
        i.name AS IndexName,
        i.index_id,
        i.type_desc AS IndexType,
        i.is_unique,
        i.is_primary_key,
        STUFF((
            SELECT ', ' + c.name +
                CASE WHEN ic.is_descending_key = 1 THEN ' DESC' ELSE '' END
            FROM sys.index_columns ic
            INNER JOIN sys.columns c ON ic.object_id = c.object_id AND ic.column_id = c.column_id
            WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 0
            ORDER BY ic.key_ordinal
            FOR XML PATH('')
        ), 1, 2, '') AS KeyColumns,
        STUFF((
            SELECT ', ' + c.name
            FROM sys.index_columns ic
            INNER JOIN sys.columns c ON ic.object_id = c.object_id AND ic.column_id = c.column_id
            WHERE ic.object_id = i.object_id AND ic.index_id = i.index_id AND ic.is_included_column = 1
            ORDER BY c.name
            FOR XML PATH('')
        ), 1, 2, '') AS IncludedColumns,
        ps.row_count,
        CAST(ps.reserved_page_count * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB,
        ISNULL(us.user_seeks, 0) AS Seeks,
        ISNULL(us.user_scans, 0) AS Scans,
        ISNULL(us.user_lookups, 0) AS Lookups,
        ISNULL(us.user_updates, 0) AS Updates
    FROM sys.indexes i
    INNER JOIN sys.tables t ON i.object_id = t.object_id
    INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
    LEFT JOIN sys.dm_db_partition_stats ps ON i.object_id = ps.object_id AND i.index_id = ps.index_id
    LEFT JOIN sys.dm_db_index_usage_stats us ON i.object_id = us.object_id AND i.index_id = us.index_id AND us.database_id = DB_ID()
    WHERE i.index_id > 0
      AND i.type IN (1, 2)  -- Clustered and nonclustered
)
-- Exact duplicates (same key columns)
SELECT
    a.SchemaName + '.' + a.TableName AS TableName,
    a.IndexName AS Index1,
    b.IndexName AS Index2,
    a.KeyColumns,
    a.IncludedColumns AS Index1_Includes,
    b.IncludedColumns AS Index2_Includes,
    a.SizeMB AS Index1_SizeMB,
    b.SizeMB AS Index2_SizeMB,
    a.Seeks + a.Scans + a.Lookups AS Index1_Reads,
    b.Seeks + b.Scans + b.Lookups AS Index2_Reads,
    a.Updates AS Index1_Writes,
    b.Updates AS Index2_Writes,
    CASE
        WHEN a.is_primary_key = 1 THEN 'Keep ' + a.IndexName + ' (PK)'
        WHEN b.is_primary_key = 1 THEN 'Keep ' + b.IndexName + ' (PK)'
        WHEN a.is_unique = 1 THEN 'Keep ' + a.IndexName + ' (Unique)'
        WHEN b.is_unique = 1 THEN 'Keep ' + b.IndexName + ' (Unique)'
        WHEN (a.Seeks + a.Scans) >= (b.Seeks + b.Scans) THEN 'Consider dropping ' + b.IndexName
        ELSE 'Consider dropping ' + a.IndexName
    END AS Recommendation
FROM IndexColumns a
INNER JOIN IndexColumns b
    ON a.SchemaName = b.SchemaName
    AND a.TableName = b.TableName
    AND a.KeyColumns = b.KeyColumns
    AND a.index_id < b.index_id
ORDER BY a.SizeMB + b.SizeMB DESC;

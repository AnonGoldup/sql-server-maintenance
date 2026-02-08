/*
    Find-HeapTables.sql

    Identifies tables without a clustered index (heaps).
    Heaps can cause performance issues due to forwarding
    pointers and inefficient scans. Reports size, row count,
    and forwarded records.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '-- Heap Tables (No Clustered Index) --';
PRINT '';

SELECT
    s.name + '.' + t.name AS TableName,
    p.rows AS RowCount,
    CAST(SUM(a.total_pages) * 8.0 / 1024 AS DECIMAL(10,2)) AS SizeMB,
    CAST(SUM(a.used_pages) * 8.0 / 1024 AS DECIMAL(10,2)) AS UsedMB,
    MAX(ios.forwarded_fetch_count) AS ForwardedFetches,
    CASE
        WHEN p.rows > 10000 AND MAX(ios.forwarded_fetch_count) > 1000
        THEN 'HIGH - Large heap with forwarding pointers'
        WHEN p.rows > 10000
        THEN 'MEDIUM - Large heap, consider adding clustered index'
        WHEN p.rows > 0
        THEN 'LOW - Small heap'
        ELSE 'EMPTY'
    END AS Priority,
    STUFF((
        SELECT ', ' + i.name
        FROM sys.indexes i
        WHERE i.object_id = t.object_id AND i.index_id > 0
        FOR XML PATH('')
    ), 1, 2, '') AS NonClusteredIndexes
FROM sys.tables t
INNER JOIN sys.schemas s ON t.schema_id = s.schema_id
INNER JOIN sys.partitions p ON t.object_id = p.object_id AND p.index_id = 0
INNER JOIN sys.allocation_units a ON p.partition_id = a.container_id
LEFT JOIN sys.dm_db_index_operational_stats(DB_ID(), NULL, 0, NULL) ios
    ON t.object_id = ios.object_id
WHERE NOT EXISTS (
    SELECT 1 FROM sys.indexes i
    WHERE i.object_id = t.object_id AND i.type = 1
)
GROUP BY s.name, t.name, t.object_id, p.rows
ORDER BY SUM(a.total_pages) DESC;

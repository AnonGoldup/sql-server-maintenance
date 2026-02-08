/*
    Analyze-BufferPoolUsage.sql

    Shows which databases and tables are consuming the
    most buffer pool memory. Helps identify memory-hungry
    objects and optimize memory allocation.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '========================================';
PRINT 'Buffer Pool Analysis - ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT '========================================';

-- 1. Buffer pool usage by database
PRINT '';
PRINT '-- Buffer Pool Usage by Database --';

SELECT
    CASE database_id
        WHEN 32767 THEN 'Resource DB'
        ELSE DB_NAME(database_id)
    END AS DatabaseName,
    COUNT(*) AS PagesInMemory,
    COUNT(*) * 8 / 1024 AS BufferMB,
    CAST(COUNT(*) * 100.0 / (SELECT COUNT(*) FROM sys.dm_os_buffer_descriptors) AS DECIMAL(5,1)) AS PctOfBuffer,
    SUM(CASE WHEN is_modified = 1 THEN 1 ELSE 0 END) AS DirtyPages,
    SUM(CASE WHEN is_modified = 1 THEN 1 ELSE 0 END) * 8 / 1024 AS DirtyMB
FROM sys.dm_os_buffer_descriptors
GROUP BY database_id
ORDER BY COUNT(*) DESC;

-- 2. Buffer pool usage by table (current database)
PRINT '';
PRINT '-- Top 25 Tables in Buffer Pool (Current Database) --';

SELECT TOP 25
    OBJECT_SCHEMA_NAME(p.object_id) + '.' + OBJECT_NAME(p.object_id) AS TableName,
    i.name AS IndexName,
    i.type_desc AS IndexType,
    COUNT(bd.page_id) AS PagesInMemory,
    COUNT(bd.page_id) * 8 / 1024 AS BufferMB,
    SUM(CASE WHEN bd.is_modified = 1 THEN 1 ELSE 0 END) AS DirtyPages,
    p.rows AS RowCount
FROM sys.dm_os_buffer_descriptors bd
INNER JOIN sys.allocation_units au ON bd.allocation_unit_id = au.allocation_unit_id
INNER JOIN sys.partitions p ON au.container_id = p.hobt_id
INNER JOIN sys.indexes i ON p.object_id = i.object_id AND p.index_id = i.index_id
WHERE bd.database_id = DB_ID()
  AND p.object_id > 100
GROUP BY p.object_id, i.name, i.type_desc, p.rows
ORDER BY COUNT(bd.page_id) DESC;

-- 3. Page Life Expectancy trend
PRINT '';
PRINT '-- Page Life Expectancy --';

SELECT
    object_name AS ObjectName,
    counter_name AS Counter,
    cntr_value AS Value,
    CASE
        WHEN cntr_value < 300 THEN 'CRITICAL - Below 300s threshold'
        WHEN cntr_value < 600 THEN 'WARNING - Low PLE'
        ELSE 'OK'
    END AS Status
FROM sys.dm_os_performance_counters
WHERE counter_name = 'Page life expectancy'
  AND object_name LIKE '%Buffer Manager%';

-- 4. Memory allocation summary
PRINT '';
PRINT '-- Memory Allocation Summary --';

SELECT
    type AS MemoryClerkType,
    SUM(pages_kb) / 1024 AS AllocatedMB
FROM sys.dm_os_memory_clerks
GROUP BY type
HAVING SUM(pages_kb) / 1024 > 10
ORDER BY SUM(pages_kb) DESC;

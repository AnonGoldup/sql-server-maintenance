/*
    Find-NonIndexedForeignKeys.sql

    Identifies foreign key columns that lack a supporting index.
    Missing indexes on foreign keys cause performance issues
    during JOIN operations and cascading updates/deletes.

    Generates CREATE INDEX statements for remediation.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '-- Foreign Keys Without Supporting Indexes --';
PRINT '';

SELECT
    OBJECT_SCHEMA_NAME(fk.parent_object_id) + '.' + OBJECT_NAME(fk.parent_object_id) AS ChildTable,
    fk.name AS ForeignKeyName,
    STUFF((
        SELECT ', ' + c.name
        FROM sys.foreign_key_columns fkc
        INNER JOIN sys.columns c ON fkc.parent_object_id = c.object_id AND fkc.parent_column_id = c.column_id
        WHERE fkc.constraint_object_id = fk.object_id
        ORDER BY fkc.constraint_column_id
        FOR XML PATH('')
    ), 1, 2, '') AS FKColumns,
    OBJECT_SCHEMA_NAME(fk.referenced_object_id) + '.' + OBJECT_NAME(fk.referenced_object_id) AS ParentTable,
    p.rows AS ChildRowCount,
    'CREATE NONCLUSTERED INDEX [IX_' + OBJECT_NAME(fk.parent_object_id) + '_' +
        STUFF((
            SELECT '_' + c.name
            FROM sys.foreign_key_columns fkc
            INNER JOIN sys.columns c ON fkc.parent_object_id = c.object_id AND fkc.parent_column_id = c.column_id
            WHERE fkc.constraint_object_id = fk.object_id
            ORDER BY fkc.constraint_column_id
            FOR XML PATH('')
        ), 1, 1, '') +
    '] ON ' + QUOTENAME(OBJECT_SCHEMA_NAME(fk.parent_object_id)) + '.' + QUOTENAME(OBJECT_NAME(fk.parent_object_id)) +
    ' (' +
        STUFF((
            SELECT ', ' + QUOTENAME(c.name)
            FROM sys.foreign_key_columns fkc
            INNER JOIN sys.columns c ON fkc.parent_object_id = c.object_id AND fkc.parent_column_id = c.column_id
            WHERE fkc.constraint_object_id = fk.object_id
            ORDER BY fkc.constraint_column_id
            FOR XML PATH('')
        ), 1, 2, '') +
    ');' AS CreateIndexScript
FROM sys.foreign_keys fk
INNER JOIN sys.partitions p ON fk.parent_object_id = p.object_id AND p.index_id IN (0, 1)
WHERE NOT EXISTS (
    SELECT 1
    FROM sys.indexes i
    INNER JOIN sys.index_columns ic ON i.object_id = ic.object_id AND i.index_id = ic.index_id
    WHERE i.object_id = fk.parent_object_id
      AND ic.is_included_column = 0
      AND EXISTS (
          SELECT fkc.parent_column_id
          FROM sys.foreign_key_columns fkc
          WHERE fkc.constraint_object_id = fk.object_id
            AND fkc.parent_column_id = ic.column_id
      )
)
ORDER BY p.rows DESC;

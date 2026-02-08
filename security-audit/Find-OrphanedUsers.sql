/*
    Find-OrphanedUsers.sql

    Identifies database users without matching server logins
    across all databases. Generates ALTER USER scripts to
    remap or DROP USER scripts to clean up.

    SQL Server 2016+
*/

SET NOCOUNT ON;

IF OBJECT_ID('tempdb..#OrphanedUsers') IS NOT NULL DROP TABLE #OrphanedUsers;
CREATE TABLE #OrphanedUsers (
    DatabaseName NVARCHAR(128),
    UserName NVARCHAR(128),
    UserType NVARCHAR(60),
    UserSID VARBINARY(85),
    FixScript NVARCHAR(MAX)
);

DECLARE @sql NVARCHAR(MAX);
DECLARE @dbname NVARCHAR(128);

DECLARE db_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT name FROM sys.databases
    WHERE database_id > 4 AND state = 0
    ORDER BY name;

OPEN db_cursor;
FETCH NEXT FROM db_cursor INTO @dbname;

WHILE @@FETCH_STATUS = 0
BEGIN
    SET @sql = '
    USE ' + QUOTENAME(@dbname) + ';
    INSERT INTO #OrphanedUsers (DatabaseName, UserName, UserType, UserSID, FixScript)
    SELECT
        DB_NAME(),
        dp.name,
        dp.type_desc,
        dp.sid,
        CASE
            WHEN sp.name IS NOT NULL
            THEN ''ALTER USER ['' + dp.name + ''] WITH LOGIN = ['' + sp.name + ''];''
            ELSE ''-- No matching login. DROP USER ['' + dp.name + ''] FROM '' + DB_NAME() + '';''
        END
    FROM sys.database_principals dp
    LEFT JOIN sys.server_principals sp ON dp.sid = sp.sid
    WHERE dp.type IN (''S'', ''U'', ''G'')
      AND dp.name NOT IN (''dbo'', ''guest'', ''INFORMATION_SCHEMA'', ''sys'')
      AND dp.name NOT LIKE ''##%''
      AND dp.authentication_type != 0
      AND sp.sid IS NULL;
    ';

    BEGIN TRY
        EXEC sp_executesql @sql;
    END TRY
    BEGIN CATCH
        PRINT 'Error on ' + @dbname + ': ' + ERROR_MESSAGE();
    END CATCH;

    FETCH NEXT FROM db_cursor INTO @dbname;
END;

CLOSE db_cursor;
DEALLOCATE db_cursor;

IF EXISTS (SELECT 1 FROM #OrphanedUsers)
BEGIN
    PRINT '-- Orphaned Users Found --';
    PRINT '';

    SELECT
        DatabaseName,
        UserName,
        UserType,
        FixScript
    FROM #OrphanedUsers
    ORDER BY DatabaseName, UserName;

    PRINT '';
    PRINT '-- Fix Scripts (review before executing) --';

    DECLARE @fix NVARCHAR(MAX);
    DECLARE fix_cursor CURSOR LOCAL FAST_FORWARD FOR
        SELECT FixScript FROM #OrphanedUsers;

    OPEN fix_cursor;
    FETCH NEXT FROM fix_cursor INTO @fix;
    WHILE @@FETCH_STATUS = 0
    BEGIN
        PRINT @fix;
        FETCH NEXT FROM fix_cursor INTO @fix;
    END;
    CLOSE fix_cursor;
    DEALLOCATE fix_cursor;
END
ELSE
BEGIN
    PRINT 'No orphaned users found.';
END;

DROP TABLE #OrphanedUsers;

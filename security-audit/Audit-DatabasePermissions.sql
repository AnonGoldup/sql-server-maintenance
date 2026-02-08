/*
    Audit-DatabasePermissions.sql

    Generates a complete permission inventory across all user databases.
    Maps server logins to database users, roles, and explicit permissions.
    Identifies over-privileged accounts and potential security gaps.

    SQL Server 2016+
*/

SET NOCOUNT ON;

-- Results table
IF OBJECT_ID('tempdb..#PermissionAudit') IS NOT NULL DROP TABLE #PermissionAudit;
CREATE TABLE #PermissionAudit (
    DatabaseName NVARCHAR(128),
    PrincipalName NVARCHAR(128),
    PrincipalType NVARCHAR(60),
    ServerLogin NVARCHAR(128),
    RoleMembership NVARCHAR(MAX),
    ExplicitPermissions NVARCHAR(MAX)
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

    -- Database role memberships
    INSERT INTO #PermissionAudit (DatabaseName, PrincipalName, PrincipalType, ServerLogin, RoleMembership, ExplicitPermissions)
    SELECT
        DB_NAME() AS DatabaseName,
        dp.name AS PrincipalName,
        dp.type_desc AS PrincipalType,
        sp.name AS ServerLogin,
        STUFF((
            SELECT '', '' + r.name
            FROM sys.database_role_members drm
            INNER JOIN sys.database_principals r ON drm.role_principal_id = r.principal_id
            WHERE drm.member_principal_id = dp.principal_id
            FOR XML PATH('''')
        ), 1, 2, '''') AS RoleMembership,
        STUFF((
            SELECT '', '' + perm.state_desc + '' '' + perm.permission_name +
                CASE WHEN perm.class_desc = ''OBJECT_OR_COLUMN''
                     THEN '' ON '' + SCHEMA_NAME(o.schema_id) + ''.'' + o.name
                     WHEN perm.class_desc = ''SCHEMA''
                     THEN '' ON SCHEMA::'' + s.name
                     ELSE ''''
                END
            FROM sys.database_permissions perm
            LEFT JOIN sys.objects o ON perm.major_id = o.object_id AND perm.class = 1
            LEFT JOIN sys.schemas s ON perm.major_id = s.schema_id AND perm.class = 3
            WHERE perm.grantee_principal_id = dp.principal_id
            FOR XML PATH('''')
        ), 1, 2, '''') AS ExplicitPermissions
    FROM sys.database_principals dp
    LEFT JOIN sys.server_principals sp ON dp.sid = sp.sid
    WHERE dp.type IN (''S'', ''U'', ''G'')
      AND dp.name NOT IN (''dbo'', ''guest'', ''INFORMATION_SCHEMA'', ''sys'')
      AND dp.name NOT LIKE ''##%'';
    ';

    BEGIN TRY
        EXEC sp_executesql @sql;
    END TRY
    BEGIN CATCH
        PRINT 'Error processing ' + @dbname + ': ' + ERROR_MESSAGE();
    END CATCH;

    FETCH NEXT FROM db_cursor INTO @dbname;
END;

CLOSE db_cursor;
DEALLOCATE db_cursor;

-- Output results
PRINT '-- Database Permission Audit --';
PRINT '';

SELECT
    DatabaseName,
    PrincipalName,
    PrincipalType,
    ISNULL(ServerLogin, '** ORPHANED **') AS ServerLogin,
    ISNULL(RoleMembership, '(none)') AS RoleMembership,
    ISNULL(ExplicitPermissions, '(none)') AS ExplicitPermissions
FROM #PermissionAudit
ORDER BY DatabaseName, PrincipalName;

-- Summary: users with elevated roles
PRINT '';
PRINT '-- Elevated Role Members (db_owner, db_securityadmin, db_ddladmin) --';

SELECT
    DatabaseName,
    PrincipalName,
    ServerLogin,
    RoleMembership
FROM #PermissionAudit
WHERE RoleMembership LIKE '%db_owner%'
   OR RoleMembership LIKE '%db_securityadmin%'
   OR RoleMembership LIKE '%db_ddladmin%'
ORDER BY DatabaseName, PrincipalName;

-- Orphaned users (no matching server login)
PRINT '';
PRINT '-- Orphaned Users (no matching server login) --';

SELECT DatabaseName, PrincipalName, PrincipalType, RoleMembership
FROM #PermissionAudit
WHERE ServerLogin IS NULL
ORDER BY DatabaseName, PrincipalName;

DROP TABLE #PermissionAudit;

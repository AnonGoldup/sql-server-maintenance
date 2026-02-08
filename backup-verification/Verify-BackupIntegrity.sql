/*
    Verify-BackupIntegrity.sql

    Validates backup chain integrity and identifies gaps.
    Checks backup age against RPO requirements and reports
    databases at risk of data loss.

    SQL Server 2016+
*/

SET NOCOUNT ON;

DECLARE @RPOHours INT = 24;  -- Recovery Point Objective in hours

PRINT 'Backup Integrity Report - ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT '========================================';

-- 1. Databases without recent backups (exceeding RPO)
PRINT '';
PRINT '-- Databases Exceeding RPO (' + CAST(@RPOHours AS VARCHAR(5)) + ' hours) --';

SELECT
    d.name AS DatabaseName,
    d.recovery_model_desc AS RecoveryModel,
    MAX(b.backup_finish_date) AS LastBackup,
    DATEDIFF(HOUR, MAX(b.backup_finish_date), GETDATE()) AS HoursSinceBackup,
    CASE
        WHEN MAX(b.backup_finish_date) IS NULL THEN 'CRITICAL - No backup found'
        WHEN DATEDIFF(HOUR, MAX(b.backup_finish_date), GETDATE()) > @RPOHours THEN 'WARNING - Exceeds RPO'
        ELSE 'OK'
    END AS Status
FROM sys.databases d
LEFT JOIN msdb.dbo.backupset b ON d.name = b.database_name
WHERE d.database_id > 4  -- Exclude system databases
  AND d.state = 0         -- Online only
GROUP BY d.name, d.recovery_model_desc
ORDER BY
    CASE WHEN MAX(b.backup_finish_date) IS NULL THEN 0 ELSE 1 END,
    MAX(b.backup_finish_date);

-- 2. Backup chain completeness (Full + Diff + Log)
PRINT '';
PRINT '-- Backup Chain Summary (Last 7 Days) --';

SELECT
    b.database_name AS DatabaseName,
    CASE b.type
        WHEN 'D' THEN 'Full'
        WHEN 'I' THEN 'Differential'
        WHEN 'L' THEN 'Transaction Log'
    END AS BackupType,
    COUNT(*) AS BackupCount,
    MAX(b.backup_finish_date) AS MostRecent,
    SUM(b.compressed_backup_size) / 1048576.0 AS TotalSizeMB
FROM msdb.dbo.backupset b
WHERE b.backup_finish_date >= DATEADD(DAY, -7, GETDATE())
GROUP BY b.database_name, b.type
ORDER BY b.database_name, b.type;

-- 3. Log backup gaps (for Full recovery model databases)
PRINT '';
PRINT '-- Transaction Log Backup Gap Detection --';

;WITH LogBackups AS (
    SELECT
        database_name,
        backup_finish_date,
        LAG(backup_finish_date) OVER (PARTITION BY database_name ORDER BY backup_finish_date) AS PreviousBackup
    FROM msdb.dbo.backupset
    WHERE type = 'L'
      AND backup_finish_date >= DATEADD(DAY, -7, GETDATE())
)
SELECT
    database_name AS DatabaseName,
    PreviousBackup,
    backup_finish_date AS NextBackup,
    DATEDIFF(MINUTE, PreviousBackup, backup_finish_date) AS GapMinutes,
    CASE
        WHEN DATEDIFF(MINUTE, PreviousBackup, backup_finish_date) > 60 THEN 'WARNING - Gap > 1 hour'
        ELSE 'OK'
    END AS Status
FROM LogBackups
WHERE PreviousBackup IS NOT NULL
  AND DATEDIFF(MINUTE, PreviousBackup, backup_finish_date) > 30
ORDER BY GapMinutes DESC;

-- 4. Verify last backup is restorable (VERIFYONLY)
PRINT '';
PRINT '-- Backup Verification (VERIFYONLY) --';

DECLARE @DBName NVARCHAR(128);
DECLARE @BackupPath NVARCHAR(500);

DECLARE verify_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT
        b.database_name,
        bmf.physical_device_name
    FROM msdb.dbo.backupset b
    INNER JOIN msdb.dbo.backupmediafamily bmf ON b.media_set_id = bmf.media_set_id
    WHERE b.backup_finish_date = (
        SELECT MAX(b2.backup_finish_date)
        FROM msdb.dbo.backupset b2
        WHERE b2.database_name = b.database_name AND b2.type = 'D'
    )
    AND b.type = 'D';

OPEN verify_cursor;
FETCH NEXT FROM verify_cursor INTO @DBName, @BackupPath;

WHILE @@FETCH_STATUS = 0
BEGIN
    BEGIN TRY
        RESTORE VERIFYONLY FROM DISK = @BackupPath;
        PRINT 'VERIFIED: ' + @DBName + ' - ' + @BackupPath;
    END TRY
    BEGIN CATCH
        PRINT 'FAILED: ' + @DBName + ' - ' + ERROR_MESSAGE();
    END CATCH;

    FETCH NEXT FROM verify_cursor INTO @DBName, @BackupPath;
END;

CLOSE verify_cursor;
DEALLOCATE verify_cursor;

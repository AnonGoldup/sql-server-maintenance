/*
    Generate-RestoreScript.sql

    Auto-generates complete RESTORE DATABASE commands from
    backup history. Builds the full restore chain:
    Full + latest Differential + all subsequent Log backups.

    Supports point-in-time restore script generation.

    SQL Server 2016+
*/

SET NOCOUNT ON;

DECLARE @DatabaseName NVARCHAR(128) = NULL;  -- NULL = all databases
DECLARE @TargetTime DATETIME = NULL;         -- NULL = latest available

IF @DatabaseName IS NULL
BEGIN
    PRINT '-- Restore Scripts for All Databases --';
    PRINT '-- Generated: ' + CONVERT(VARCHAR, GETDATE(), 120);
    PRINT '';
END;

DECLARE @dbname NVARCHAR(128);
DECLARE db_cursor CURSOR LOCAL FAST_FORWARD FOR
    SELECT DISTINCT database_name
    FROM msdb.dbo.backupset
    WHERE (@DatabaseName IS NULL OR database_name = @DatabaseName)
      AND type = 'D'
    ORDER BY database_name;

OPEN db_cursor;
FETCH NEXT FROM db_cursor INTO @dbname;

WHILE @@FETCH_STATUS = 0
BEGIN
    PRINT '-- ============================================';
    PRINT '-- Restore script for: ' + @dbname;
    PRINT '-- ============================================';
    PRINT '';

    -- Find latest full backup
    DECLARE @FullBackupDate DATETIME;
    DECLARE @FullBackupPath NVARCHAR(500);
    DECLARE @FullMediaSetId INT;

    SELECT TOP 1
        @FullBackupDate = b.backup_finish_date,
        @FullBackupPath = bmf.physical_device_name,
        @FullMediaSetId = b.media_set_id
    FROM msdb.dbo.backupset b
    INNER JOIN msdb.dbo.backupmediafamily bmf ON b.media_set_id = bmf.media_set_id
    WHERE b.database_name = @dbname AND b.type = 'D'
    ORDER BY b.backup_finish_date DESC;

    IF @FullBackupPath IS NOT NULL
    BEGIN
        PRINT 'RESTORE DATABASE ' + QUOTENAME(@dbname);
        PRINT 'FROM DISK = N''' + @FullBackupPath + '''';
        PRINT 'WITH NORECOVERY, REPLACE, STATS = 10;';
        PRINT 'GO';
        PRINT '';

        -- Find latest differential after the full
        DECLARE @DiffBackupPath NVARCHAR(500);
        DECLARE @DiffBackupDate DATETIME;

        SELECT TOP 1
            @DiffBackupPath = bmf.physical_device_name,
            @DiffBackupDate = b.backup_finish_date
        FROM msdb.dbo.backupset b
        INNER JOIN msdb.dbo.backupmediafamily bmf ON b.media_set_id = bmf.media_set_id
        WHERE b.database_name = @dbname
          AND b.type = 'I'
          AND b.backup_finish_date > @FullBackupDate
        ORDER BY b.backup_finish_date DESC;

        IF @DiffBackupPath IS NOT NULL
        BEGIN
            PRINT '-- Differential backup (' + CONVERT(VARCHAR, @DiffBackupDate, 120) + ')';
            PRINT 'RESTORE DATABASE ' + QUOTENAME(@dbname);
            PRINT 'FROM DISK = N''' + @DiffBackupPath + '''';
            PRINT 'WITH NORECOVERY;';
            PRINT 'GO';
            PRINT '';
        END;

        -- Transaction log backups after the differential (or full if no diff)
        DECLARE @LogStartDate DATETIME = ISNULL(@DiffBackupDate, @FullBackupDate);
        DECLARE @LogPath NVARCHAR(500);
        DECLARE @LogDate DATETIME;
        DECLARE @LogCount INT = 0;

        DECLARE log_cursor CURSOR LOCAL FAST_FORWARD FOR
            SELECT
                bmf.physical_device_name,
                b.backup_finish_date
            FROM msdb.dbo.backupset b
            INNER JOIN msdb.dbo.backupmediafamily bmf ON b.media_set_id = bmf.media_set_id
            WHERE b.database_name = @dbname
              AND b.type = 'L'
              AND b.backup_finish_date > @LogStartDate
            ORDER BY b.backup_finish_date;

        OPEN log_cursor;
        FETCH NEXT FROM log_cursor INTO @LogPath, @LogDate;

        WHILE @@FETCH_STATUS = 0
        BEGIN
            SET @LogCount = @LogCount + 1;
            PRINT '-- Log backup ' + CAST(@LogCount AS VARCHAR) + ' (' + CONVERT(VARCHAR, @LogDate, 120) + ')';
            PRINT 'RESTORE LOG ' + QUOTENAME(@dbname);
            PRINT 'FROM DISK = N''' + @LogPath + '''';

            FETCH NEXT FROM log_cursor INTO @LogPath, @LogDate;

            IF @@FETCH_STATUS = 0
                PRINT 'WITH NORECOVERY;';
            ELSE
            BEGIN
                IF @TargetTime IS NOT NULL
                    PRINT 'WITH RECOVERY, STOPAT = ''' + CONVERT(VARCHAR, @TargetTime, 120) + ''';';
                ELSE
                    PRINT 'WITH RECOVERY;';
            END;

            PRINT 'GO';
            PRINT '';
        END;

        CLOSE log_cursor;
        DEALLOCATE log_cursor;

        IF @LogCount = 0
        BEGIN
            PRINT '-- No log backups to apply. Recover now:';
            PRINT 'RESTORE DATABASE ' + QUOTENAME(@dbname) + ' WITH RECOVERY;';
            PRINT 'GO';
            PRINT '';
        END;

        PRINT '-- Verify:';
        PRINT 'DBCC CHECKDB (' + QUOTENAME(@dbname) + ') WITH NO_INFOMSGS;';
        PRINT 'GO';
        PRINT '';
    END
    ELSE
        PRINT '-- No full backup found for ' + @dbname;

    SET @FullBackupPath = NULL;
    SET @DiffBackupPath = NULL;

    FETCH NEXT FROM db_cursor INTO @dbname;
END;

CLOSE db_cursor;
DEALLOCATE db_cursor;

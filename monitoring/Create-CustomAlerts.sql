/*
    Create-CustomAlerts.sql

    Creates SQL Agent alerts for critical error conditions:
    - Severity 17-25 errors (resource, fatal, integrity)
    - Error 825 (read-retry, potential disk failure)
    - Error 832 (page checksum failure)
    - Error 855/856 (memory corruption)

    Requires an operator to be configured for notifications.

    SQL Server 2016+
*/

SET NOCOUNT ON;

-- Ensure a DBA operator exists
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysoperators WHERE name = 'DBA')
BEGIN
    EXEC msdb.dbo.sp_add_operator
        @name = N'DBA',
        @enabled = 1,
        @email_address = N'dba@company.com';
    PRINT 'Created DBA operator.';
END;

-- Severity-based alerts (17-25)
DECLARE @sev INT = 17;
WHILE @sev <= 25
BEGIN
    DECLARE @alertName NVARCHAR(128) = N'Severity ' + CAST(@sev AS VARCHAR(2)) + ' Error';

    IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysalerts WHERE name = @alertName)
    BEGIN
        EXEC msdb.dbo.sp_add_alert
            @name = @alertName,
            @severity = @sev,
            @enabled = 1,
            @delay_between_responses = 60,
            @include_event_description_in = 1;

        EXEC msdb.dbo.sp_add_notification
            @alert_name = @alertName,
            @operator_name = N'DBA',
            @notification_method = 1;  -- Email

        PRINT 'Created alert: ' + @alertName;
    END
    ELSE
        PRINT 'Alert already exists: ' + @alertName;

    SET @sev = @sev + 1;
END;

-- Error 825: Read-retry (potential disk failure)
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysalerts WHERE name = N'Error 825 - Read Retry')
BEGIN
    EXEC msdb.dbo.sp_add_alert
        @name = N'Error 825 - Read Retry',
        @message_id = 825,
        @severity = 0,
        @enabled = 1,
        @delay_between_responses = 60,
        @include_event_description_in = 1;

    EXEC msdb.dbo.sp_add_notification
        @alert_name = N'Error 825 - Read Retry',
        @operator_name = N'DBA',
        @notification_method = 1;

    PRINT 'Created alert: Error 825 - Read Retry';
END;

-- Error 832: Page checksum changed (memory corruption indicator)
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysalerts WHERE name = N'Error 832 - Page Checksum')
BEGIN
    EXEC msdb.dbo.sp_add_alert
        @name = N'Error 832 - Page Checksum',
        @message_id = 832,
        @severity = 0,
        @enabled = 1,
        @delay_between_responses = 60,
        @include_event_description_in = 1;

    EXEC msdb.dbo.sp_add_notification
        @alert_name = N'Error 832 - Page Checksum',
        @operator_name = N'DBA',
        @notification_method = 1;

    PRINT 'Created alert: Error 832 - Page Checksum';
END;

-- Error 855: Uncorrectable hardware memory corruption
IF NOT EXISTS (SELECT 1 FROM msdb.dbo.sysalerts WHERE name = N'Error 855 - Hardware Memory Corruption')
BEGIN
    EXEC msdb.dbo.sp_add_alert
        @name = N'Error 855 - Hardware Memory Corruption',
        @message_id = 855,
        @severity = 0,
        @enabled = 1,
        @delay_between_responses = 60,
        @include_event_description_in = 1;

    EXEC msdb.dbo.sp_add_notification
        @alert_name = N'Error 855 - Hardware Memory Corruption',
        @operator_name = N'DBA',
        @notification_method = 1;

    PRINT 'Created alert: Error 855 - Hardware Memory Corruption';
END;

-- Summary
PRINT '';
PRINT '-- Active Alerts --';
SELECT name, enabled, severity, message_id, delay_between_responses
FROM msdb.dbo.sysalerts
ORDER BY name;

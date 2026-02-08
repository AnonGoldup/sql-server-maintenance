/*
    Monitor-BlockedProcesses.sql

    Creates an Extended Events session that captures blocking
    chains exceeding a configurable duration threshold.
    Stores events in a ring buffer for analysis.

    Prerequisites: blocked process threshold must be set:
        EXEC sp_configure 'blocked process threshold', 10;
        RECONFIGURE;

    SQL Server 2016+
*/

-- Set blocked process threshold (seconds)
EXEC sp_configure 'show advanced options', 1;
RECONFIGURE;
EXEC sp_configure 'blocked process threshold', 10;
RECONFIGURE;

-- Drop existing session if it exists
IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name = 'Monitor_BlockedProcesses')
    DROP EVENT SESSION Monitor_BlockedProcesses ON SERVER;

-- Create Extended Events session
CREATE EVENT SESSION Monitor_BlockedProcesses ON SERVER
ADD EVENT sqlserver.blocked_process_report (
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.username,
        sqlserver.sql_text,
        sqlserver.client_hostname,
        sqlserver.client_app_name
    )
),
ADD EVENT sqlserver.lock_escalation (
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.sql_text
    )
    WHERE escalated_lock_count > 0
)
ADD TARGET package0.ring_buffer (
    SET max_memory = 4096  -- 4 MB ring buffer
),
ADD TARGET package0.event_file (
    SET filename = N'Monitor_BlockedProcesses',
        max_file_size = 50,      -- 50 MB per file
        max_rollover_files = 5   -- Keep 5 files
)
WITH (
    MAX_MEMORY = 4096 KB,
    EVENT_RETENTION_MODE = ALLOW_SINGLE_EVENT_LOSS,
    MAX_DISPATCH_LATENCY = 5 SECONDS,
    STARTUP_STATE = ON
);

-- Start the session
ALTER EVENT SESSION Monitor_BlockedProcesses ON SERVER STATE = START;

PRINT 'Extended Events session Monitor_BlockedProcesses created and started.';
PRINT 'Blocked process threshold: 10 seconds';

-- Query to read captured events:
/*
SELECT
    event_data.value('(event/@timestamp)[1]', 'DATETIME2') AS EventTime,
    event_data.value('(event/data[@name="duration"]/value)[1]', 'BIGINT') / 1000000 AS DurationSec,
    event_data.value('(event/data[@name="database_name"]/value)[1]', 'NVARCHAR(128)') AS DatabaseName,
    event_data.value('(event/data[@name="blocked_process"]/value)[1]', 'NVARCHAR(MAX)') AS BlockedProcessReport
FROM (
    SELECT CAST(target_data AS XML) AS target_data
    FROM sys.dm_xe_session_targets t
    INNER JOIN sys.dm_xe_sessions s ON t.event_session_address = s.address
    WHERE s.name = 'Monitor_BlockedProcesses'
      AND t.target_name = 'ring_buffer'
) AS raw
CROSS APPLY target_data.nodes('RingBufferTarget/event') AS n(event_data)
ORDER BY EventTime DESC;
*/

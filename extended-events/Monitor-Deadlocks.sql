/*
    Monitor-Deadlocks.sql

    Creates an Extended Events session to capture deadlock
    graphs with full query text and resource details.
    Events are written to file for historical analysis.

    SQL Server 2016+
*/

-- Drop existing session
IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name = 'Monitor_Deadlocks')
    DROP EVENT SESSION Monitor_Deadlocks ON SERVER;

-- Create Extended Events session
CREATE EVENT SESSION Monitor_Deadlocks ON SERVER
ADD EVENT sqlserver.xml_deadlock_report (
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.username,
        sqlserver.client_hostname,
        sqlserver.client_app_name
    )
),
ADD EVENT sqlserver.lock_deadlock (
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.sql_text,
        sqlserver.username
    )
),
ADD EVENT sqlserver.lock_deadlock_chain (
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.sql_text
    )
)
ADD TARGET package0.event_file (
    SET filename = N'Monitor_Deadlocks',
        max_file_size = 50,
        max_rollover_files = 10
),
ADD TARGET package0.ring_buffer (
    SET max_memory = 4096
)
WITH (
    MAX_MEMORY = 4096 KB,
    EVENT_RETENTION_MODE = ALLOW_SINGLE_EVENT_LOSS,
    MAX_DISPATCH_LATENCY = 5 SECONDS,
    STARTUP_STATE = ON
);

ALTER EVENT SESSION Monitor_Deadlocks ON SERVER STATE = START;

PRINT 'Extended Events session Monitor_Deadlocks created and started.';

-- Query to read deadlock graphs:
/*
SELECT
    event_data.value('(event/@timestamp)[1]', 'DATETIME2') AS EventTime,
    event_data.value('(event/data[@name="xml_report"]/value)[1]', 'NVARCHAR(MAX)') AS DeadlockGraph
FROM (
    SELECT CAST(target_data AS XML) AS target_data
    FROM sys.dm_xe_session_targets t
    INNER JOIN sys.dm_xe_sessions s ON t.event_session_address = s.address
    WHERE s.name = 'Monitor_Deadlocks'
      AND t.target_name = 'ring_buffer'
) AS raw
CROSS APPLY target_data.nodes('RingBufferTarget/event') AS n(event_data)
ORDER BY EventTime DESC;
*/

-- Query to read from event file:
/*
SELECT
    CAST(event_data AS XML).value('(event/@timestamp)[1]', 'DATETIME2') AS EventTime,
    CAST(event_data AS XML).value('(event/data[@name="xml_report"]/value)[1]', 'NVARCHAR(MAX)') AS DeadlockGraph
FROM sys.fn_xe_file_target_read_file('Monitor_Deadlocks*.xel', NULL, NULL, NULL)
ORDER BY EventTime DESC;
*/

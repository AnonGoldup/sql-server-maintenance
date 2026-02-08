/*
    Monitor-LongRunningQueries.sql

    Extended Events session to capture queries exceeding
    a configurable duration threshold. Captures query text,
    execution plan, and resource usage.

    SQL Server 2016+
*/

DECLARE @ThresholdMs INT = 5000;  -- 5 seconds in milliseconds

-- Drop existing session
IF EXISTS (SELECT 1 FROM sys.server_event_sessions WHERE name = 'Monitor_LongRunningQueries')
    DROP EVENT SESSION Monitor_LongRunningQueries ON SERVER;

-- Create Extended Events session
DECLARE @sql NVARCHAR(MAX) = '
CREATE EVENT SESSION Monitor_LongRunningQueries ON SERVER
ADD EVENT sqlserver.sql_statement_completed (
    SET collect_statement = (1)
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.username,
        sqlserver.client_hostname,
        sqlserver.client_app_name,
        sqlserver.sql_text,
        sqlserver.query_hash,
        sqlserver.query_plan_hash
    )
    WHERE duration >= ' + CAST(@ThresholdMs * 1000 AS VARCHAR(20)) + '
      AND sqlserver.is_system = 0
),
ADD EVENT sqlserver.rpc_completed (
    ACTION (
        sqlserver.session_id,
        sqlserver.database_name,
        sqlserver.username,
        sqlserver.client_hostname,
        sqlserver.client_app_name,
        sqlserver.sql_text
    )
    WHERE duration >= ' + CAST(@ThresholdMs * 1000 AS VARCHAR(20)) + '
      AND sqlserver.is_system = 0
)
ADD TARGET package0.event_file (
    SET filename = N''Monitor_LongRunningQueries'',
        max_file_size = 100,
        max_rollover_files = 5
),
ADD TARGET package0.ring_buffer (
    SET max_memory = 8192
)
WITH (
    MAX_MEMORY = 8192 KB,
    EVENT_RETENTION_MODE = ALLOW_SINGLE_EVENT_LOSS,
    MAX_DISPATCH_LATENCY = 10 SECONDS,
    STARTUP_STATE = ON
);';

EXEC sp_executesql @sql;

ALTER EVENT SESSION Monitor_LongRunningQueries ON SERVER STATE = START;

PRINT 'Extended Events session Monitor_LongRunningQueries created and started.';
PRINT 'Duration threshold: ' + CAST(@ThresholdMs AS VARCHAR(10)) + ' ms';

-- Query to read captured events:
/*
SELECT
    event_data.value('(event/@timestamp)[1]', 'DATETIME2') AS EventTime,
    event_data.value('(event/data[@name="duration"]/value)[1]', 'BIGINT') / 1000 AS DurationMs,
    event_data.value('(event/data[@name="cpu_time"]/value)[1]', 'BIGINT') / 1000 AS CPUMs,
    event_data.value('(event/data[@name="logical_reads"]/value)[1]', 'BIGINT') AS LogicalReads,
    event_data.value('(event/data[@name="writes"]/value)[1]', 'BIGINT') AS Writes,
    event_data.value('(event/data[@name="row_count"]/value)[1]', 'BIGINT') AS RowCount,
    event_data.value('(event/action[@name="database_name"]/value)[1]', 'NVARCHAR(128)') AS DatabaseName,
    event_data.value('(event/action[@name="username"]/value)[1]', 'NVARCHAR(128)') AS UserName,
    event_data.value('(event/action[@name="client_hostname"]/value)[1]', 'NVARCHAR(128)') AS ClientHost,
    event_data.value('(event/data[@name="statement"]/value)[1]', 'NVARCHAR(MAX)') AS QueryText
FROM (
    SELECT CAST(target_data AS XML) AS target_data
    FROM sys.dm_xe_session_targets t
    INNER JOIN sys.dm_xe_sessions s ON t.event_session_address = s.address
    WHERE s.name = 'Monitor_LongRunningQueries'
      AND t.target_name = 'ring_buffer'
) AS raw
CROSS APPLY target_data.nodes('RingBufferTarget/event') AS n(event_data)
ORDER BY EventTime DESC;
*/

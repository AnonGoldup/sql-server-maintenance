/*
    Find-ImplicitConversions.sql

    Identifies queries in the plan cache suffering from
    implicit type conversions. These cause index scans
    instead of seeks and are a common source of
    performance degradation.

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '-- Queries with Implicit Conversions in Plan Cache --';
PRINT '';

;WITH XMLNAMESPACES (DEFAULT 'http://schemas.microsoft.com/sqlserver/2004/07/showplan')
SELECT TOP 25
    qs.total_worker_time / 1000 AS TotalCPU_ms,
    qs.execution_count AS Executions,
    qs.total_worker_time / NULLIF(qs.execution_count, 0) / 1000 AS AvgCPU_ms,
    qs.total_logical_reads / NULLIF(qs.execution_count, 0) AS AvgReads,
    DB_NAME(st.dbid) AS DatabaseName,
    SUBSTRING(st.text, (qs.statement_start_offset/2)+1,
        ((CASE qs.statement_end_offset
            WHEN -1 THEN DATALENGTH(st.text)
            ELSE qs.statement_end_offset
        END - qs.statement_start_offset)/2) + 1) AS QueryText,
    warnings.value('@Expression', 'NVARCHAR(500)') AS ConversionExpression,
    qp.query_plan
FROM sys.dm_exec_query_stats qs
CROSS APPLY sys.dm_exec_sql_text(qs.sql_handle) st
CROSS APPLY sys.dm_exec_query_plan(qs.plan_handle) qp
CROSS APPLY qp.query_plan.nodes('//Warnings/PlanAffectingConvert') AS w(warnings)
WHERE warnings.value('@ConvertIssue', 'NVARCHAR(100)') = 'Seek Plan'
ORDER BY qs.total_worker_time DESC;

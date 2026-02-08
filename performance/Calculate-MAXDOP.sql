/*
    Calculate-MAXDOP.sql

    Recommends optimal MAXDOP setting based on server
    hardware configuration: NUMA nodes, physical cores,
    and logical processors.

    Follows Microsoft and community best practice guidelines.

    SQL Server 2016+
*/

SET NOCOUNT ON;

DECLARE @NumaNodes INT;
DECLARE @PhysicalCPUs INT;
DECLARE @LogicalCPUs INT;
DECLARE @CoresPerNuma INT;
DECLARE @CurrentMAXDOP INT;
DECLARE @RecommendedMAXDOP INT;

SELECT @LogicalCPUs = cpu_count,
       @PhysicalCPUs = cpu_count / hyperthread_ratio
FROM sys.dm_os_sys_info;

SELECT @NumaNodes = COUNT(DISTINCT parent_node_id)
FROM sys.dm_os_schedulers
WHERE status = 'VISIBLE ONLINE'
  AND is_online = 1;

SET @CoresPerNuma = @PhysicalCPUs / @NumaNodes;

SELECT @CurrentMAXDOP = CAST(value_in_use AS INT)
FROM sys.configurations
WHERE name = 'max degree of parallelism';

-- Recommendation logic
IF @PhysicalCPUs = 1
    SET @RecommendedMAXDOP = 1;
ELSE IF @NumaNodes = 1
BEGIN
    IF @CoresPerNuma <= 8
        SET @RecommendedMAXDOP = @CoresPerNuma;
    ELSE
        SET @RecommendedMAXDOP = 8;
END
ELSE
BEGIN
    IF @CoresPerNuma <= 8
        SET @RecommendedMAXDOP = @CoresPerNuma;
    ELSE
        SET @RecommendedMAXDOP = 8;
END;

PRINT '========================================';
PRINT 'MAXDOP Recommendation';
PRINT '========================================';
PRINT '';
PRINT 'Hardware Configuration:';
PRINT '  NUMA Nodes:        ' + CAST(@NumaNodes AS VARCHAR(10));
PRINT '  Physical CPUs:     ' + CAST(@PhysicalCPUs AS VARCHAR(10));
PRINT '  Logical CPUs:      ' + CAST(@LogicalCPUs AS VARCHAR(10));
PRINT '  Cores per NUMA:    ' + CAST(@CoresPerNuma AS VARCHAR(10));
PRINT '';
PRINT 'Current MAXDOP:      ' + CAST(@CurrentMAXDOP AS VARCHAR(10));
PRINT 'Recommended MAXDOP:  ' + CAST(@RecommendedMAXDOP AS VARCHAR(10));

IF @CurrentMAXDOP != @RecommendedMAXDOP
BEGIN
    PRINT '';
    PRINT '** Current setting differs from recommendation **';
    PRINT 'To apply: EXEC sp_configure ''max degree of parallelism'', ' + CAST(@RecommendedMAXDOP AS VARCHAR(10)) + '; RECONFIGURE;';
END
ELSE
    PRINT 'Current setting matches recommendation.';

-- Cost threshold check
DECLARE @CostThreshold INT;
SELECT @CostThreshold = CAST(value_in_use AS INT)
FROM sys.configurations
WHERE name = 'cost threshold for parallelism';

PRINT '';
PRINT 'Cost Threshold for Parallelism: ' + CAST(@CostThreshold AS VARCHAR(10));
IF @CostThreshold = 5
    PRINT '** Default value (5) - consider raising to 25-50 based on workload **';

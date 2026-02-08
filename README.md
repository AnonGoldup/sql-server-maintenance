# SQL Server Maintenance Scripts

Production-tested T-SQL scripts for SQL Server database maintenance, monitoring, and performance optimization.

## Overview

These scripts are used in production environments to maintain SQL Server databases supporting enterprise applications with 150+ daily users. They cover the core maintenance tasks every DBA needs: index optimization, statistics management, backup verification, health monitoring, capacity planning, and performance analysis.

## Scripts

### Index Maintenance
- **Rebuild-FragmentedIndexes.sql** - Identifies and rebuilds indexes exceeding fragmentation thresholds
- Configurable thresholds (reorganize vs rebuild)
- Logs all maintenance actions for audit compliance

### Statistics
- **Update-OutdatedStatistics.sql** - Updates statistics that have exceeded staleness thresholds
- Targets tables with significant row modifications
- Supports full scan and sampled updates

### Backup Verification
- **Verify-BackupIntegrity.sql** - Validates backup chain integrity and recoverability
- Checks for gaps in backup schedules
- Reports backup age against RPO requirements

### Health Checks
- **Database-HealthCheck.sql** - Comprehensive database health assessment
- Checks database status, file growth, error logs, and configuration
- Designed for daily automated execution

### Capacity
- **Storage-Monitoring.sql** - Tracks database and file growth trends
- Monitors disk space utilization and forecasts growth
- Alerts when thresholds are approaching

### Performance
- **Query-Performance-Analysis.sql** - Identifies expensive queries and missing indexes
- Analyzes wait statistics and resource bottlenecks
- Supports root cause analysis for performance incidents

## Usage

All scripts are designed to run on SQL Server 2016+ and are safe for production use:

```sql
-- Run index maintenance during a maintenance window
EXEC sp_executesql @stmt = N'...'
-- Or execute directly in SSMS
```

Scripts log their actions to a `DBA_MaintenanceLog` table for audit trails and trend analysis.

## Environment

- SQL Server 2016+
- Tested on databases with 100+ tables and 250+ indexes
- Compatible with SQL Server Express, Standard, and Enterprise editions

## License

MIT

/*
    Check-EncryptionStatus.sql

    Audits encryption status across the SQL Server instance:
    - Transparent Data Encryption (TDE) status per database
    - Certificate inventory and expiry dates
    - Connection encryption enforcement
    - Backup encryption settings

    SQL Server 2016+
*/

SET NOCOUNT ON;

PRINT '========================================';
PRINT 'Encryption Status Audit - ' + CONVERT(VARCHAR, GETDATE(), 120);
PRINT '========================================';

-- 1. TDE Status
PRINT '';
PRINT '-- Transparent Data Encryption (TDE) Status --';

SELECT
    d.name AS DatabaseName,
    CASE
        WHEN dek.encryption_state IS NULL THEN 'Not Encrypted'
        WHEN dek.encryption_state = 0 THEN 'No encryption key'
        WHEN dek.encryption_state = 1 THEN 'Unencrypted'
        WHEN dek.encryption_state = 2 THEN 'Encryption in progress'
        WHEN dek.encryption_state = 3 THEN 'Encrypted'
        WHEN dek.encryption_state = 4 THEN 'Key change in progress'
        WHEN dek.encryption_state = 5 THEN 'Decryption in progress'
        WHEN dek.encryption_state = 6 THEN 'Protection change in progress'
    END AS EncryptionState,
    dek.key_algorithm AS Algorithm,
    dek.key_length AS KeyLength,
    c.name AS CertificateName,
    c.expiry_date AS CertExpiry,
    CASE
        WHEN c.expiry_date < GETDATE() THEN 'EXPIRED'
        WHEN c.expiry_date < DATEADD(DAY, 30, GETDATE()) THEN 'EXPIRING SOON'
        ELSE 'OK'
    END AS CertStatus
FROM sys.databases d
LEFT JOIN sys.dm_database_encryption_keys dek ON d.database_id = dek.database_id
LEFT JOIN sys.certificates c ON dek.encryptor_thumbprint = c.thumbprint
WHERE d.database_id > 4
ORDER BY d.name;

-- 2. Certificate Inventory
PRINT '';
PRINT '-- Certificate Inventory (master database) --';

SELECT
    name AS CertificateName,
    subject AS Subject,
    start_date AS ValidFrom,
    expiry_date AS ValidUntil,
    DATEDIFF(DAY, GETDATE(), expiry_date) AS DaysUntilExpiry,
    CASE
        WHEN expiry_date < GETDATE() THEN 'EXPIRED'
        WHEN expiry_date < DATEADD(DAY, 30, GETDATE()) THEN 'EXPIRING SOON'
        WHEN expiry_date < DATEADD(DAY, 90, GETDATE()) THEN 'WARNING'
        ELSE 'OK'
    END AS Status,
    pvt_key_encryption_type_desc AS KeyProtection
FROM master.sys.certificates
WHERE name NOT LIKE '##%'
ORDER BY expiry_date;

-- 3. Connection Encryption
PRINT '';
PRINT '-- Active Connection Encryption --';

SELECT
    encrypt_option AS Encrypted,
    auth_scheme AS AuthScheme,
    COUNT(*) AS ConnectionCount
FROM sys.dm_exec_connections
GROUP BY encrypt_option, auth_scheme
ORDER BY ConnectionCount DESC;

-- Unencrypted connections detail
PRINT '';
PRINT '-- Unencrypted Connections --';

SELECT
    c.session_id,
    s.login_name,
    s.host_name,
    s.program_name,
    c.client_net_address,
    c.auth_scheme
FROM sys.dm_exec_connections c
INNER JOIN sys.dm_exec_sessions s ON c.session_id = s.session_id
WHERE c.encrypt_option = 'FALSE'
  AND s.session_id != @@SPID
ORDER BY s.login_name;

-- 4. Backup Encryption
PRINT '';
PRINT '-- Recent Backup Encryption Status --';

SELECT
    database_name AS DatabaseName,
    CASE type
        WHEN 'D' THEN 'Full'
        WHEN 'I' THEN 'Differential'
        WHEN 'L' THEN 'Log'
    END AS BackupType,
    backup_finish_date AS BackupDate,
    CASE
        WHEN key_algorithm IS NOT NULL THEN 'Encrypted (' + key_algorithm + ')'
        ELSE 'Not Encrypted'
    END AS EncryptionStatus,
    encryptor_type AS EncryptorType
FROM msdb.dbo.backupset
WHERE backup_finish_date >= DATEADD(DAY, -7, GETDATE())
ORDER BY database_name, backup_finish_date DESC;

-- 5. Force Encryption Setting
PRINT '';
PRINT '-- Server Force Encryption Setting --';

DECLARE @ForceEncryption INT;
EXEC master.dbo.xp_instance_regread
    N'HKEY_LOCAL_MACHINE',
    N'SOFTWARE\Microsoft\Microsoft SQL Server\MSSQLServer\SuperSocketNetLib',
    N'ForceEncryption',
    @ForceEncryption OUTPUT;

PRINT 'Force Encryption: ' + CASE @ForceEncryption WHEN 1 THEN 'ENABLED' ELSE 'DISABLED' END;

PRINT '';
PRINT '========================================';
PRINT 'Encryption Audit Complete';
PRINT '========================================';

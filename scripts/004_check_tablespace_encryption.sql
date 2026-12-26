-- Run as ADMIN
-- Check the encryption algorithm, cipher mode and TDE status for the DATA tablespaces
SELECT t.name          AS tablespace_name,
       e.encryptedts   AS encrypted,
       e.encryptionalg AS encryption_algorithm,
       e.ciphermode    AS cipher_mode,
       e.status        AS encryption_status
FROM   v$tablespace t
JOIN   v$encrypted_tablespaces e
       ON e.ts# = t.ts#
      AND e.con_id = t.con_id
WHERE  t.name LIKE 'DATA%'
ORDER BY t.name;
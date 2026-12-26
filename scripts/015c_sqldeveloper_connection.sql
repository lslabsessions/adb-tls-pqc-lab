-- Check the network protocol and client information for the current database session

SELECT DISTINCT
       SYS_CONTEXT('USERENV', 'NETWORK_PROTOCOL') AS network_protocol,
       client_driver,
       client_version
FROM   v$session_connect_info
WHERE  sid = SYS_CONTEXT('USERENV', 'SID');
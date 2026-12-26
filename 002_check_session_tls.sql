-- Check the network protocol, TLS version and cipher suite
-- for the current database session
SELECT SYS_CONTEXT('USERENV', 'NETWORK_PROTOCOL') AS network_protocol,
       SYS_CONTEXT('USERENV', 'TLS_VERSION')      AS tls_version,
       SYS_CONTEXT('USERENV', 'TLS_CIPHERSUITE')  AS tls_cipher_suite
FROM   dual;

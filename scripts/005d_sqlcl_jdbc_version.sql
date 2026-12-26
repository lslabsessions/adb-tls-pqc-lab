-- SQLcl connection using wallet

-- In PowerShell:
sql.exe /nolog

-- In SQLcl:
-SET CLOUDCONFIG C:\wallet\Wallet_example.zip
CONNECT app_dev@example_low

-- Display JDBC driver and database information

SHOW JDBC

# Show the Java runtime used by SQLcl without opening a database connection.
Write-Host 'Java used by SQLcl (SHOW JAVA)'
"SHOW JAVA`nEXIT" | sql.exe /nolog |
    Select-String 'java\.home=|java\.vendor=|java\.version=|os\.arch=|os\.name='

# Test 014 identifies the signature algorithms used in one TLS 1.3 connection
# with mutual authentication (mTLS). The key exchange group appears separately
# 014a and 014b show how the issuers signed the server and client certificates
# 014c and 014d show how the server and client signed the handshake
# The EXECUTION.md defines $lab. The command runs from the project root
# .\scripts\014_mtls_signatures.ps1 @lab

param(
    [string]$WalletPath, [string]$ServiceAlias, [string]$DbUser,
    [string]$SqlclPath = 'sql.exe', [string]$JavaPath = 'java.exe'
)
$ErrorActionPreference = 'Stop'
if (!$WalletPath -or !$ServiceAlias -or !$DbUser -or !$SqlclPath -or !$JavaPath) {
    throw 'Check the five values in $lab.'
}
if (!(Test-Path -LiteralPath $WalletPath -PathType Leaf)) { throw 'Wallet ZIP not found.' }

# MtlsSignatures.java uses LabSetup.java from the same folder to read the wallet
if (!(Test-Path -LiteralPath (Join-Path $PSScriptRoot 'LabSetup.java'))) {
    throw 'Copy both 014 files next to LabSetup.java from tests 011-013.'
}

# The script finds the JDBC driver and wallet libraries in the SQLcl lib folder
# Java connects directly to the database. SQLcl stays closed
$sql = Get-Command $SqlclPath -CommandType Application | Select-Object -First 1
$lib = Join-Path (Split-Path (Split-Path $sql.Path)) 'lib'
$jars = foreach ($name in 'ojdbc11','oraclepki','osdt_core','osdt_cert') {
    $jar = Get-ChildItem $lib -Recurse -File -Filter "$name*.jar" |
        Where-Object { $_.BaseName -eq $name -or $_.BaseName -like "$name-[0-9]*" } |
        Select-Object -First 1
    if ($jar) { $jar.FullName }
    elseif ($name -in 'ojdbc11','oraclepki') { throw "Missing $name.jar" }
}

# The classpath lists the JAR files that Java needs
$classpath = $jars -join [IO.Path]::PathSeparator
$source = Join-Path $PSScriptRoot 'MtlsSignatures.java'

# Java receives the wallet ZIP path, service alias and user name
# The database password is entered in the terminal
& $JavaPath -cp $classpath $source $WalletPath $ServiceAlias $DbUser

# Exit code 1 indicates an error. Code 2 means the trace report is incomplete
if ($LASTEXITCODE -ne 0) { Write-Warning '014 incomplete.' }

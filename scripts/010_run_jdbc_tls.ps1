# This script calls 010_JdbcTls.java
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$WalletPath,
    [Parameter(Mandatory=$true)][string]$ServiceAlias,
    [Parameter(Mandatory=$true)][string]$DbUser,
    [string]$SqlclPath = 'sql.exe',
    [string]$JavaPath = 'java.exe',
    [switch]$Tls13
)
$ErrorActionPreference = 'Stop'

# The script finds sql.exe and java.exe by path or name
$sqlcl = Get-Command $SqlclPath -CommandType Application | Select-Object -First 1
$java = Get-Command $JavaPath -CommandType Application | Select-Object -First 1

# The JDBC driver is in the SQLcl lib folder. This test does not start SQLcl
$homeDir = Split-Path (Split-Path $sqlcl.Path -Parent) -Parent
$lib = Join-Path $homeDir 'lib'
$jdbc = Join-Path $lib 'ojdbc11.jar'
if (!(Test-Path -LiteralPath $jdbc)) { throw 'Missing ojdbc11.jar in the SQLcl lib folder.' }

# Java needs libraries to read the wallet
$jars = @($jdbc)
foreach ($prefix in 'oraclepki','osdt_core','osdt_cert') {
    $jar = Get-ChildItem -LiteralPath $lib -File -Recurse -Filter "$prefix*.jar" |
        Where-Object { $_.Name -match ('^'+$prefix+'(?:[-.][0-9][0-9.-]*)?\.jar$') } |
        Select-Object -First 1
    if ($jar) { $jars += $jar.FullName }
    elseif ($prefix -eq 'oraclepki') { throw 'Missing oraclepki.jar in the SQLcl lib folder.' }
}

# The Java file is in the same folder as this script
$source = Join-Path $PSScriptRoot '010_JdbcTls.java'
if (!(Test-Path -LiteralPath $source)) { throw 'Missing 010_JdbcTls.java.' }
$wallet = (Get-Item -LiteralPath $WalletPath).FullName

# -cp tells Java where to find the JAR files
# The program receives the wallet path, service alias and user name
$javaArgs = @('-cp',($jars -join [IO.Path]::PathSeparator),$source,$wallet,$ServiceAlias,$DbUser)
# -Tls13 adds 13 as the fourth argument
if ($Tls13) { $javaArgs += '13' }

# @javaArgs passes each argument separately
& $java.Path @javaArgs
if ($LASTEXITCODE -ne 0) { Write-Warning 'JDBC run did not complete successfully.' }

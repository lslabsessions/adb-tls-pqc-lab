<#
JDBC connections to Oracle Autonomous Database with Java 25

011 checks which TLS version and group the server selects with the Java defaults.
012 tests one key exchange group at a time with TLS 1.3.
013 compares JDBC connection times for a classical group and a hybrid group.

Each command starts JdbcLab.java once. SQLcl supplies the JDBC driver but stays closed
The commands ran from the project root with $lab defined as shown in EXECUTION.md.
The numbers below match the screenshots. The Java version check in 011a ran separately.

# 011b - Original wallet settings and default Java groups
.\scripts\011_013_jdbc.ps1 @lab -Test 011

LabSetup.java sets SSL_VERSION=1.3 in a temporary copy of tnsnames.ora for 012 and 013.

# 012a - Classical group
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group secp256r1

# 012b - Hybrid group
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group X25519MLKEM768

# 012c - Hybrid group
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group SecP256r1MLKEM768

# 012d - Hybrid group
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group SecP384r1MLKEM1024

In 012e and 012f, each block sets the cipher suite for one run and then restores the previous Java options

# 012e - Same group as 012b with AES-256-GCM
$previousOptions = $env:JAVA_TOOL_OPTIONS
try {
    $env:JAVA_TOOL_OPTIONS = "$previousOptions -Djdk.tls.client.cipherSuites=TLS_AES_256_GCM_SHA384"
    .\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group X25519MLKEM768
} finally {
    $env:JAVA_TOOL_OPTIONS = $previousOptions
}

# 012f - Same group as 012d with AES-256-GCM
$previousOptions = $env:JAVA_TOOL_OPTIONS
try {
    $env:JAVA_TOOL_OPTIONS = "$previousOptions -Djdk.tls.client.cipherSuites=TLS_AES_256_GCM_SHA384"
    .\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group SecP384r1MLKEM1024
} finally {
    $env:JAVA_TOOL_OPTIONS = $previousOptions
}

Timing.java opens two warm-up connections before the ten measured connections in each run.
The second pair repeats the same tests in reverse order.

# 013a - Classical, first run
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group secp256r1 -Samples 10

# 013b - Hybrid, first run
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group SecP256r1MLKEM768 -Samples 10

# 013c - Hybrid, second run
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group SecP256r1MLKEM768 -Samples 10

# 013d - Classical, second run
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group secp256r1 -Samples 10

#>
param(
    [string]$WalletPath, [string]$ServiceAlias, [string]$DbUser,
    [string]$SqlclPath = 'sql.exe', [string]$JavaPath = 'java.exe',
    [ValidateSet('011','012','013')][string]$Test = '011',
    [ValidateSet('secp256r1','X25519MLKEM768','SecP256r1MLKEM768','SecP384r1MLKEM1024')]
    [string]$Group,
    [ValidateRange(5,30)][int]$Samples = 10
)
$ErrorActionPreference = 'Stop'
if (!$WalletPath -or !$ServiceAlias -or !$DbUser) { throw 'Check the wallet, alias and user in @lab.' }
if ($Test -eq '011' -and $Group) { throw '011 uses the JDK defaults.' }
if ($Test -ne '011' -and !$Group) { throw 'Choose a group for 012 or 013.' }

# This loop finds the JDBC driver and wallet libraries in the SQLcl lib folder.
$sql = Get-Command $SqlclPath -CommandType Application | Select-Object -First 1
$lib = Join-Path (Split-Path (Split-Path $sql.Path)) 'lib'
$jars = foreach ($name in 'ojdbc11','oraclepki','osdt_core','osdt_cert') {
    $jar = Get-ChildItem $lib -Recurse -File -Filter "$name*.jar" |
        Where-Object { $_.BaseName -eq $name -or $_.BaseName -like "$name-[0-9]*" } |
        Select-Object -First 1
    if ($jar) { $jar.FullName }
    elseif ($name -in 'ojdbc11','oraclepki') { throw "Missing $name.jar" }
}

# In 011, Java offers its default groups. In 012 and 013, -Group limits the offer to one group
$options = @()
if ($Group) { $options += "-Djdk.tls.namedGroups=$Group" }

# The classpath tells Java where to find the JAR files
$classpath = $jars -join [IO.Path]::PathSeparator
$source = Join-Path $PSScriptRoot 'JdbcLab.java'
& $JavaPath @options -cp $classpath $source $WalletPath $ServiceAlias $DbUser $Test $Samples
if ($LASTEXITCODE -ne 0) { Write-Warning 'The JDBC test failed.' }

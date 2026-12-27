# Test 017 compares two ways to connect to the same database with SQLcl and Java 25
# The trace shows which TLS versions the client offers and what the server selects

# PowerShell commands from the project root, with $lab defined in EXECUTION.md
# .\scripts\017_sqlcl_java25.ps1 -Lab $lab -Test 017a
# .\scripts\017_sqlcl_java25.ps1 -Lab $lab -Test 017b

param(
    [Parameter(Mandatory=$true)][hashtable]$Lab,
    [Parameter(Mandatory=$true)][ValidateSet('017a','017b')][string]$Test
)
$ErrorActionPreference = 'Stop'

# Both tests need java.exe and sql.exe. Only 017b reads the wallet path from $lab
$required = @('JavaPath', 'SqlclPath')
if ($Test -eq '017b') { $required += 'WalletPath' }
foreach ($key in $required) {
    if (!$Lab[$key] -or !(Test-Path -LiteralPath $Lab[$key] -PathType Leaf)) {
        throw "Check $key in the lab settings. Use a full file path."
    }
}

# 017a reuses 010d. SQLcl reads the wallet ZIP specified by SET CLOUDCONFIG
# 017b reuses 010c. PowerShell extracts the wallet files and sets TNS_ADMIN
if ($Test -eq '017a') {
    $mode = 'SET CLOUDCONFIG'
    $scriptFile = Join-Path $PSScriptRoot '010d_sqlcl_thin_cloudconfig.ps1'
} else {
    $mode = 'TNS_ADMIN'
    $scriptFile = Join-Path $PSScriptRoot '010c_sqlcl_tns_admin.ps1'
}
if (!(Test-Path -LiteralPath $scriptFile)) { throw "Missing script for $mode." }
if (!(Select-String -LiteralPath $scriptFile -SimpleMatch '-thin' -Quiet)) {
    throw 'Use the corrected 010 script with the -thin option.'
}

# JavaPath points to the executable. JAVA_HOME points to the JDK folder above bin
$bin = Split-Path -Parent $Lab.JavaPath
$oldHome = $env:JAVA_HOME
$oldPath = $env:Path
try {
    # The Java 25 bin folder comes first on PATH during this test
    $env:JAVA_HOME = Split-Path -Parent $bin
    $env:Path = "$bin;$oldPath"

    # This first SQLcl session checks the Java version without connecting to the database
    # The test stops here if SQLcl does not report Java 25
    $sql = $Lab.SqlclPath
    $details = "SHOW JAVA`nEXIT" | & $sql -thin /nolog
    $version = $details | Select-String '^\s*java\.version=\s*(\S+)' | Select-Object -First 1
    if (!$version) { throw 'Cannot verify the SQLcl runtime with SHOW JAVA.' }
    $java = $version.Matches[0].Groups[1].Value
    if ($java -notmatch '^25(\.|$)') { throw "SQLcl loaded Java $java. Test cancelled." }

    Write-Host "$Test | $mode | SQLcl preflight Java $java"
    # The selected script opens a second SQLcl session and waits for EXIT
    if ($Test -eq '017a') {
        # 017a - Manual commands at the SQL> prompt (example ZIP path)
        # SET CLOUDCONFIG C:\db_wallet\Wallet_ADBFRAI.zip
        # CONNECT APP_DEV@adbfrai_tp
        # SHOW JDBC
        # SELECT 'Connection successful' AS result FROM dual;
        # EXIT
        & $scriptFile -SqlclPath $sql
    } else {
        # 017b - Manual commands at the SQL> prompt
        # CONNECT APP_DEV@adbfrai_tp
        # SHOW JDBC
        # SELECT 'Connection successful' AS result FROM dual;
        # EXIT
        & $scriptFile -WalletPath $Lab.WalletPath -SqlclPath $sql
    }
    # The trace summary appears after EXIT. The line below repeats the first Java check
    Write-Host "$Test | $mode | SQLcl preflight Java $java"
} finally {
    # The previous Java settings are restored even if the test fails
    $env:JAVA_HOME = $oldHome
    $env:Path = $oldPath
}

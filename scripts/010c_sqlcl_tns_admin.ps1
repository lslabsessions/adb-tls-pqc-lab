# $WalletPath is the path to the wallet ZIP passed to this PowerShell script.
[CmdletBinding()]
param(
    [Parameter(Mandatory=$true)][string]$WalletPath,
    [string]$SqlclPath = 'sql.exe'
)
$ErrorActionPreference='Stop'
Add-Type -AssemblyName System.IO.Compression.FileSystem
$sqlcl = Get-Command $SqlclPath -CommandType Application | Select-Object -First 1

# The script saves these settings and restores them when the test ends.
$previous = @($env:TNS_ADMIN,$env:JAVA_TOOL_OPTIONS,$env:ORACLE_HOME)
$dir = Join-Path ([IO.Path]::GetTempPath()) ('adb-lab-'+[guid]::NewGuid().ToString('N'))
$null = New-Item -ItemType Directory -Path $dir
try {
    # PowerShell extracts the required files to a temporary folder.
    $zip = [IO.Compression.ZipFile]::OpenRead((Get-Item -LiteralPath $WalletPath).FullName)
    try {
        foreach ($name in 'tnsnames.ora','ojdbc.properties','cwallet.sso','sqlnet.ora') {
            $entry = $zip.GetEntry($name)
            if (!$entry) {
                if ($name -eq 'sqlnet.ora') { continue }
                throw "Wallet missing $name"
            }
            [IO.Compression.ZipFileExtensions]::ExtractToFile($entry,(Join-Path $dir $name))
        }
    } finally { $zip.Dispose() }

    # TNS_ADMIN tells SQLcl where to find the extracted tnsnames.ora file.
    # SQLcl looks up the service alias (e.g. adbfrai_tp) in that file.
    # This test runs without SET CLOUDCONFIG.
    $env:TNS_ADMIN = $dir
    $env:ORACLE_HOME = $null

    # Java records the TLS handshake in the trace. This option leaves the TLS version unchanged.
	$env:JAVA_TOOL_OPTIONS = "$($previous[1]) -Djavax.net.debug=ssl:handshake".Trim()
    $trace = Join-Path $dir 'trace.log'
    Write-Host 'SQLcl - JDBC Thin with TLS handshake tracing enabled.'

    # -thin selects the JDBC Thin driver. /nolog starts SQLcl without connecting.
    # PowerShell saves the trace in trace.log and waits for SQLcl to exit.
    $proc = Start-Process -FilePath $sqlcl.Path -ArgumentList @('-thin','/nolog') -NoNewWindow -Wait -PassThru -RedirectStandardError $trace

	# Commands entered manually at the SQL> prompt in this test
	# CONNECT APP_DEV@adbfrai_tp
	# SHOW JDBC
	# SELECT 'Connection successful' AS result FROM dual;
	# EXIT

	# After EXIT, PowerShell reads the TLS handshake trace.
    $state = ''
    $n = 0
    Write-Host '010c | -thin | TNS_ADMIN | no SET CLOUDCONFIG'

    # After EXIT, the script reads the trace one line at a time.
    foreach ($line in (Get-Content -LiteralPath $trace)) {
        if ($line -match '^javax\.net\.ssl\|' -or $line.Trim() -eq ')') { $state = '' }
        if ($line -match 'Produced ClientHello handshake message') { $state='client'; $n++; Write-Host "ClientHello $n" }
        if ($line -match 'Consuming ServerHello handshake message') { $state='server' }

        # ClientHello lists the TLS versions and groups offered by the client.
        if ($state -eq 'client' -and $line -match '"(versions|named groups)"\s*:\s*"?\[([^\]]+)\]') {
            Write-Host "Offered $($Matches[1]): $($Matches[2])"
        }

        # ServerHello shows the cipher suite and group chosen by the server.
        if ($state -eq 'server' -and $line -match '"(cipher suite|named group)"\s*:\s*"?([a-z0-9_]+)') {
            Write-Host "Server $($Matches[1]): $($Matches[2])"
        }

        # Java reports the agreed TLS version on a separate line.
        if ($line -match 'Negotiated protocol version:\s*(TLSv[\d.]+)') { Write-Host "Negotiated protocol: $($Matches[1])" }
    }
    if (!$n) { Write-Warning 'No JSSE ClientHello detected. Check SHOW JDBC and connection status.' }
    if ($proc.ExitCode) { Write-Warning "SQLcl exit code $($proc.ExitCode)" }
} finally {
    # The original settings are restored even if the test fails.
    $env:TNS_ADMIN = $previous[0]
    $env:JAVA_TOOL_OPTIONS = $previous[1]
    $env:ORACLE_HOME = $previous[2]
    # Deleting the temporary folder removes the wallet copies and the trace.
    Remove-Item -LiteralPath $dir -Recurse -Force
}
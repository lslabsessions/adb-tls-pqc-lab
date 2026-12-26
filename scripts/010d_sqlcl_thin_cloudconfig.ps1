# Test 010d uses SET CLOUDCONFIG in SQLcl. PowerShell does not extract the wallet files or set TNS_ADMIN.
[CmdletBinding()]
param(
    [string]$SqlclPath = 'sql.exe',
    [switch]$AllSuites
)

$ErrorActionPreference = 'Stop'
$sqlcl = Get-Command -Name $SqlclPath -CommandType Application -ErrorAction Stop |
    Select-Object -First 1
if (-not $sqlcl -or -not $sqlcl.Path) {
    throw 'SQLcl not found. Use -SqlclPath with the full path to sql.exe.'
}

$previousOptions = $env:JAVA_TOOL_OPTIONS
$traceFile = [System.IO.Path]::GetTempFileName()

try {
    # This Java option records the TLS handshake without forcing a TLS version.
    $env:JAVA_TOOL_OPTIONS = "$previousOptions -Djavax.net.debug=ssl:handshake".Trim()

    Write-Host 'SQLcl - JDBC Thin with TLS handshake tracing enabled.'

    # -thin selects the JDBC Thin driver. /nolog starts SQLcl without connecting.
    $options = @{
        FilePath = $sqlcl.Path
        ArgumentList = @('-thin','/nolog')
        NoNewWindow = $true
        Wait = $true
        PassThru = $true
        RedirectStandardError = $traceFile
    }

    # Wait = $true keeps PowerShell on this line until SQLcl closes.
    $process = Start-Process @options

    # Commands entered manually at the SQL> prompt in this test
    # SET CLOUDCONFIG C:\db_wallet\Wallet_ADBFRAI.zip
    # CONNECT APP_DEV@adbfrai_tp
    # SHOW JDBC
    # SELECT 'Connection successful' AS result FROM dual;
    # EXIT

    # After EXIT, PowerShell checks the SQLcl exit code.

    if ($process.ExitCode -ne 0) {
        Write-Warning "SQLcl exited with code $($process.ExitCode)."
    }

    # After EXIT, the script reads the trace. One session can contain several handshakes.
    Write-Host '010d | SQLcl -thin | SET CLOUDCONFIG (manual)'
    $inServer = $false
    $selected = @()
    $offers = @()
    $protocols = @()
    $offer = $null
    foreach ($line in (Get-Content -LiteralPath $traceFile)) {
        if ($line -match '^javax\.net\.ssl\|' -or $line.Trim() -eq ')') { $inServer = $false }

        # ServerHello shows the cipher suite and group selected by the server, when available.
        if ($line -match 'Consuming ServerHello handshake message') {
            $inServer = $true
            $offer = $null
            continue
        }
        if ($inServer -and $line -match '"(cipher suite|named group)"\s*:\s*"?([a-z0-9_]+)') {
            $selected += "Server $($Matches[1]): $($Matches[2])"
        }

        # Each ClientHello contains a separate offer from the client.
        if ($line -match 'Produced ClientHello handshake message') {
            $offer = [pscustomobject]@{
                Versions = 'Not observed'
                Groups = 'Not observed'
                Suites = 'Not observed'
            }
            $offers += $offer
            continue
        }

        # Java reports the negotiated TLS version on a separate line.
        if ($line -match 'Negotiated protocol version:\s*(TLSv[\d.]+)') {
            $protocols += $Matches[1]
        }
        if ($line -match '^javax\.net\.ssl\|' -or $line.Trim() -eq ')') {
            $offer = $null
        }
        if ($null -eq $offer) { continue }

        # The versions list shows what the client offers. The older version field can still show TLS 1.2.
        if ($line -match '"(versions|named groups|cipher suites)"\s*:\s*"?\[([^\]]+)\]') {
            $field = $Matches[1]
            $value = $Matches[2]
            switch ($field) {
                'versions'     { $offer.Versions = $value }
                'named groups' { $offer.Groups = $value }
                'cipher suites' { $offer.Suites = $value }
            }
        }
    }

    Write-Host "ClientHello messages : $($offers.Count)"
    if (!$offers.Count) { Write-Warning 'No JSSE ClientHello detected. Check the connection and trace format.' }

    # Offers with the same versions, groups and cipher suites appear together.
    foreach ($profile in ($offers | Group-Object -Property @('Versions','Groups','Suites'))) {
        $item = $profile.Group[0]
        Write-Host "Identical offers     : $($profile.Count)"
        Write-Host "Offered versions     : $($item.Versions)"
        Write-Host "Offered groups       : $($item.Groups)"
        $suites = @($item.Suites -split ',\s*')

        # -AllSuites lists every cipher suite offered by the client.
        if ($AllSuites) {
            Write-Host 'Offered cipher suites:'
            foreach ($suite in $suites) { Write-Host "  $suite" }
        } elseif ($item.Suites -eq 'Not observed') {
            Write-Host 'Cipher suites        : Not observed'
        } else {
            Write-Host "Cipher suite entries : $($suites.Count) (use -AllSuites to list)"
            foreach ($suite in $suites) {
                if ($suite -match '^TLS_(AES_|CHACHA20_)') { Write-Host "  $suite" }
            }
        }
    }
    $selected | Sort-Object -Unique | ForEach-Object { Write-Host $_ }

    # The script counts how often Java reported each negotiated TLS version.
    foreach ($p in ($protocols | Group-Object)) {
        Write-Host "Negotiated protocol  : $($p.Name) (observations: $($p.Count))"
    }
    if (!$protocols.Count) { Write-Warning 'No negotiated protocol observed.' }
}
finally {
    # PowerShell restores the previous Java options and deletes the trace.
    $env:JAVA_TOOL_OPTIONS = $previousOptions
    Remove-Item -LiteralPath $traceFile -Force
}

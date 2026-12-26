# Display the versions of SQLcl, Java, VS Code,
# the Oracle SQL Developer extension for VS Code and curl.
# SQLcl and the SQL Developer extension for VS Code may use
# a different Java version from the one available on PATH.
Write-Host 'SQLcl'
if (Get-Command sql.exe -CommandType Application -ErrorAction SilentlyContinue) {
    sql.exe -version
} else {
    Write-Host 'sql.exe not found on PATH'
}

Write-Host 'Java on PATH'
if (Get-Command java.exe -CommandType Application -ErrorAction SilentlyContinue) {
    java.exe -version
} else {
    Write-Host 'java.exe not found on PATH'
}

Write-Host 'VS Code and the Oracle SQL Developer extension for VS Code'
if (Get-Command code.cmd -CommandType Application -ErrorAction SilentlyContinue) {
    code.cmd --version | Select-Object -First 1
    $extensions = code.cmd --list-extensions --show-versions | Where-Object { $_ -match '^oracle\.' }
    if ($extensions) {
        $extensions
    } else {
        Write-Host 'No Oracle extensions listed'
    }
} else {
    Write-Host 'code.cmd not found on PATH'
}

Write-Host 'curl and TLS backend'
if (Get-Command curl.exe -CommandType Application -ErrorAction SilentlyContinue) {
    curl.exe --version | Select-Object -First 1
} else {
    Write-Host 'curl.exe not found on PATH'
}

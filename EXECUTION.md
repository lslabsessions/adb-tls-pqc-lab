# Running the Oracle Autonomous AI Database 26ai connection tests

[Back to results and recommendations](README.md)

[Setup](#setup) · [Database](#database) · [Client versions](#client-versions) · [Java 21](#java-21) · [JSSE traces](#how-i-read-the-jsse-traces) · [Java 25](#java-25) · [Timing](#timing) · [Signatures](#signatures) · [Desktop](#desktop) · [VS Code](#vs-code) · [SQLcl with Java 25](#sqlcl-with-java-25) · [References](#references)

I kept the original test numbers to match the screenshots. Gaps correspond to experiments left out of this write-up.

## Setup

I used Oracle AI Database 26ai Enterprise Edition `23.26.4.1.0`, an Autonomous Database Serverless instance in Frankfurt, and a wallet for mutual TLS (mTLS). The command-line tests used the `adbfrai_tp` service on TCP port 1522. The desktop captures identify the endpoint and port but do not establish which service alias was used.

The examples assume an interactive PowerShell console on Windows in the repository root, with `scripts/` and `screenshots/` beside this guide. SQLcl 26.3.2 and Java 21 were on my `PATH`. I kept a separate JDK 25 installation. The direct JDBC tests load the driver and wallet libraries from SQLcl's `lib` directory without starting SQLcl.

The wallet ZIP is not included in the repository. The Java helpers expect a unique, single-line TCPS alias with server DN matching enabled, along with `tnsnames.ora`, `ojdbc.properties` and `cwallet.sso`. The tests that request TLS 1.3 modify a temporary copy of the descriptor. I entered the database password at the prompt. Wallets, raw traces, connection URLs and packet captures can contain sensitive information.

### PowerShell variables

I defined `$lab` and `$params` in the same PowerShell session before running the scripts. These are the paths and names from my environment.

```powershell
$lab = @{
    WalletPath   = "$env:USERPROFILE\Oracle_Autonomous_Database\Wallet_ADBFRAI.zip"
    SqlclPath    = 'C:\Oracle\sqlcl-26.3.2\sqlcl\bin\sql.exe'
    JavaPath     = 'C:\Oracle\jdk-25.0.5.1\bin\java.exe'
    ServiceAlias = 'adbfrai_tp'
    DbUser       = 'APP_DEV'
}

# Test 010 uses the JDK reported by SQLcl in 005c.
$params = $lab.Clone()
$params.JavaPath = 'C:\Program Files\Java\jdk-21.0.13.1\bin\java.exe'
```

`$params` is a copy of `$lab` with the Java 21 executable. PowerShell passes these values as named arguments with `@params` or `@lab`. Test 017 takes the whole table as `-Lab $lab`. Tests 010c and 010d start SQLcl separately, so the runtime reported by `SHOW JAVA` matters there.

### Reading the evidence

- The SQL session reports the network protocol and client details.
- In the Java Secure Socket Extension (JSSE) trace, `ClientHello` shows the client offer. `ServerHello` shows the selection. A successful query confirms that the database session worked.
- For the graphical clients I started Wireshark on the active interface before opening a fresh connection. My **capture filter** was `tcp port 1522`. The filters in 015 and 016 are **display filters**. I matched the messages within one TCP stream. When several handshakes appeared, I checked the stream number before comparing packets.
- In TLS 1.3 the selected version appears in `supported_versions` and the selected group in `key_share`. The legacy version field can still read TLS 1.2.

## Database

### 002 · What the session reported

In a VS Code worksheet I ran [002_check_session_tls.sql](scripts/002_check_session_tls.sql). The result was `tcps` with `NULL` in both TLS columns. That left the version and cipher suite unresolved for this session.

```sql
SELECT SYS_CONTEXT('USERENV', 'NETWORK_PROTOCOL') AS network_protocol,
       SYS_CONTEXT('USERENV', 'TLS_VERSION')      AS tls_version,
       SYS_CONTEXT('USERENV', 'TLS_CIPHERSUITE')  AS tls_cipher_suite
FROM   dual;
```

**002 · TCPS session with two null TLS fields**

![002 — TCPS session with two null TLS fields](screenshots/002_vscode_tcps_session.jpg)

### 004c · Encryption at rest

I ran [004_check_tablespace_encryption.sql](scripts/004_check_tablespace_encryption.sql) as `ADMIN` in Database Actions. The query checks tablespace names starting with `DATA`. The row for `DATA` showed encryption enabled, `AES256`, `XTS` and status `NORMAL`. This describes the tablespace on disk. I checked the network connection separately.

**004c · TDE settings for the DATA tablespace**

![004c — TDE settings for the DATA tablespace](screenshots/004c_adb_tde_cipher_mode.jpg)

## Client versions

### 005a · Local inventory

[005_check_client_versions.ps1](scripts/005_check_client_versions.ps1) reported SQLcl 26.3.2, Java 21.0.13.1 on `PATH`, VS Code 1.150.0 and `oracle.sql-developer@26.3.2`. The last identifier belongs to the Oracle SQL Developer extension for VS Code. The script also lists curl and its TLS backend. Desktop has its own version check in 015a.

```powershell
.\scripts\005_check_client_versions.ps1
```

**005a · SQLcl, Java on PATH, VS Code, Oracle extensions and curl**

![005a — SQLcl, Java on PATH, VS Code, Oracle extensions and curl](screenshots/005a_client_versions.jpg)

### 005c · Java loaded by SQLcl

[005c_sqlcl_java_version.ps1](scripts/005c_sqlcl_java_version.ps1) runs `SHOW JAVA` through `sql.exe /nolog`. SQLcl also reported Java 21.0.13.1. I used the reported `java.home` to set `$params.JavaPath` for 010.

```powershell
.\scripts\005c_sqlcl_java_version.ps1
```

**005c · SQLcl runtime reported by SHOW JAVA**

![005c — SQLcl runtime reported by SHOW JAVA](screenshots/005c_sqlcl_java_version.jpg)

### 005d · JDBC driver and database versions

I used [005d_sqlcl_jdbc_version.sql](scripts/005d_sqlcl_jdbc_version.sql) as a reference and entered each command manually.

**1. PowerShell**

I started SQLcl without connecting to the database.

```powershell
sql.exe /nolog
```

**2. SQLcl**

At the `SQL>` prompt, I specified the wallet ZIP and connected as `APP_DEV`. I entered the password when prompted, then ran `SHOW JDBC`.

```sql
SET CLOUDCONFIG C:\db_wallet\Wallet_ADBFRAI.zip
CONNECT APP_DEV@adbfrai_tp
SHOW JDBC
```

The database reported `23.26.4.1.0` and the Oracle JDBC driver reported `23.26.2.0.0`. I closed this session with `EXIT` before the trace tests.

**005d · Database and JDBC versions from SHOW JDBC**

![005d — Database and JDBC versions from SHOW JDBC](screenshots/005d_sqlcl_jdbc_version.jpg)

## Java 21

### How I read the JSSE traces

The first difference I found between 010c and 010d was in the **client offer**. With `TNS_ADMIN`, SQLcl offered TLS 1.3 and 1.2. With `SET CLOUDCONFIG`, it offered only TLS 1.2. That difference was visible before the server replied.

I could compare both connections with the direct JDBC test because all three used Java Secure Socket Extension (JSSE) to log the TLS handshake. I enabled the same Java property in two ways.

In **010**, the Java program sets the property before opening the JDBC connection.

```java
System.setProperty("javax.net.debug","ssl:handshake");
```

In **010c and 010d**, PowerShell adds the following option to `JAVA_TOOL_OPTIONS` before starting SQLcl. The Java process that runs SQLcl picks it up at startup.

```text
-Djavax.net.debug=ssl:handshake
```

This setting turns on logging. In the second run of 010, the separate `-Tls13` switch adds `SSL_VERSION=1.3` to a temporary copy of the connection descriptor. That is what restricts the connection to TLS 1.3.

| Test | How the connection opens | Where the trace goes | How the summary is produced |
|---|---|---|---|
| 010 | Java connects directly with the JDBC driver from SQLcl | Java captures standard error in memory | The Java method `report()` reads the trace after the connection attempt. |
| 010c | SQLcl uses `TNS_ADMIN` to find the extracted wallet files | PowerShell redirects standard error to `trace.log` in the temporary wallet folder | After `EXIT`, PowerShell lists each client offer and the server fields it finds. |
| 010d | SQLcl uses the wallet ZIP specified by `SET CLOUDCONFIG` | PowerShell redirects standard error to a temporary file | After `EXIT`, PowerShell groups identical offers and counts how often each TLS version was negotiated. |

Both PowerShell scripts delete the temporary trace and restore the previous `JAVA_TOOL_OPTIONS` value when they finish.

I used three messages to read the output.

| Text in the JSSE trace | What I checked |
|---|---|
| `Produced ClientHello handshake message` | TLS versions and groups offered by the client. |
| `Consuming ServerHello handshake message` | Cipher suite selected by the server and, for TLS 1.3, the selected group. |
| `Negotiated protocol version` | TLS version reported by Java for the connection. |

The screenshots show summaries generated by the scripts. For example, `Offered versions` comes from the client message, while `Negotiated protocol` comes from a separate trace line. In 010d, `-AllSuites` expands the list of cipher suites in the summary without changing the offer.

I used one database connection per SQLcl session because a Java process can log several handshakes. The scripts match text in the trace, so a change in the JDK log format can leave a field missing from the summary. A missing field alone cannot establish what the client or server supports.

### 010 · Original descriptor and explicit TLS 1.3

[010_run_jdbc_tls.ps1](scripts/010_run_jdbc_tls.ps1) runs [010_JdbcTls.java](scripts/010_JdbcTls.java) from the same directory. Both commands use `@params` from [Setup](#setup).

```powershell
.\scripts\010_run_jdbc_tls.ps1 @params
.\scripts\010_run_jdbc_tls.ps1 @params -Tls13
```

The original descriptor offered TLS 1.3 and 1.2. With `-Tls13` the offer contained only TLS 1.3. Both connections negotiated TLS 1.3, `secp256r1` and `TLS_AES_128_GCM_SHA256`. Restricting the version changed the offer and left the selected group unchanged.

**010 · Both Java 21 offers and the two server selections**

![010 — Both Java 21 offers and the two server selections](screenshots/010_jdbc_tls_comparison.jpg)

### Interactive SQLcl tests

For 010c, 010d, 017a and 017b, PowerShell starts SQLcl with `-thin /nolog` and waits. The `SQL>` prompt means the session is ready for the manual commands below. SQLcl prompts for the password after `CONNECT`.

I kept the `SHOW JDBC` output visible in 010c and 010d to compare the driver URLs. The optional `SHOW JAVA` command shows the runtime.

After `EXIT`, PowerShell reads the trace and prints the TLS summary. Each screenshot shows the query result and the summary together.

### 010c · SQLcl with TNS_ADMIN

[010c_sqlcl_tns_admin.ps1](scripts/010c_sqlcl_tns_admin.ps1)

The launcher extracted the wallet files into a temporary directory. The client offered TLS 1.3 and 1.2. The server selected TLS 1.3 with `secp256r1`.

**1. PowerShell**

```powershell
$wallet = $lab.WalletPath
$sqlcl = $lab.SqlclPath

.\scripts\010c_sqlcl_tns_admin.ps1 `
    -WalletPath $wallet `
    -SqlclPath $sqlcl
```

**2. SQLcl**

The script sets `TNS_ADMIN`, so the first command at `SQL>` is `CONNECT`. This session skips `SET CLOUDCONFIG`.

```sql
CONNECT APP_DEV@adbfrai_tp
SHOW JDBC
SELECT 'Connection successful' AS result FROM dual;
EXIT
```

**3. Back in PowerShell**

The TLS summary appears after SQLcl closes.

**010c · SQLcl with Java 21 and TNS_ADMIN**

![010c — SQLcl with Java 21 and TNS_ADMIN](screenshots/010c_sqlcl_tns_admin.jpg)

### 010d · SQLcl with SET CLOUDCONFIG

[010d_sqlcl_thin_cloudconfig.ps1](scripts/010d_sqlcl_thin_cloudconfig.ps1)

The client offered only TLS 1.2. The connection used `TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256`. The difference was already visible in the client offer.

**1. PowerShell**

```powershell
.\scripts\010d_sqlcl_thin_cloudconfig.ps1 -SqlclPath $lab.SqlclPath
```

**2. SQLcl**

I entered the wallet ZIP path directly in SQLcl. The example uses the same wallet as the other tests. The local path can differ from the one shown here.

```sql
SET CLOUDCONFIG C:\db_wallet\Wallet_ADBFRAI.zip
CONNECT APP_DEV@adbfrai_tp
SHOW JDBC
SELECT 'Connection successful' AS result FROM dual;
EXIT
```

**3. Back in PowerShell**

The TLS summary appears after SQLcl closes.

**010d · SQLcl with Java 21 and SET CLOUDCONFIG**

![010d — SQLcl with Java 21 and SET CLOUDCONFIG](screenshots/010d_sqlcl_thin_cloudconfig.jpg)

### What SHOW JDBC revealed in 010c and 010d

I used `CONNECT APP_DEV@adbfrai_tp` in both sessions. Both reported Oracle JDBC driver `23.26.2.0.0`, but the **Driver URL** field looked different.

| Test | Driver URL shown by SQLcl | TLS versions offered | Negotiated TLS |
|---|---|---|---|
| 010c · `TNS_ADMIN` | `jdbc:oracle:thin:@adbfrai_tp` | 1.3 and 1.2 | 1.3 |
| 010d · `SET CLOUDCONFIG` | `jdbc:oracle:thin:@(description=...)` | 1.2 only | 1.2 |

In 010c, the URL showed the service alias. In 010d, it showed the full connection descriptor, including `protocol=tcps`, `port=1522` and `ssl_server_dn_match=yes`. I abbreviated the descriptor in the table and masked the database-specific part of `SERVICE_NAME` in the screenshot.

The URL tells me how SQLcl displayed each connection. The JSSE trace shows that the two sessions offered different TLS versions before the server replied. These results alone do not explain why the offers differed.

## Java 25

### 011a · Two Java installations

The first command resolved to Java 21.0.13.1. The second executable reported Java 25.0.5.1.

```powershell
java -version
$java25 = $lab.JavaPath
& $java25 -version
```

**011a · Java 21 on PATH and Java 25 by full path**

![011a — Java 21 on PATH and Java 25 by full path](screenshots/011a_java_versions.jpg)

### 011b · JDBC with the JDK defaults

[011_013_jdbc.ps1](scripts/011_013_jdbc.ps1) runs [JdbcLab.java](scripts/JdbcLab.java) with [LabSetup.java](scripts/LabSetup.java). I used the original descriptor and left the list of named groups at its JDK default. The offer included `X25519MLKEM768`. The server selected that group and TLS 1.3. The Oracle JDBC driver was still `23.26.2.0.0`.

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 011
```

**011b · Java 25 default offer and selected hybrid group**

![011b — Java 25 default offer and selected hybrid group](screenshots/011b_jdbc_java25_default.jpg)

### 012 · One group per connection

For these six connections I requested TLS 1.3. I restricted the client to one group with `-Group`. The launcher passes it to Java through `jdk.tls.namedGroups`. Each connection succeeded with the group shown below.

| Test | Only group offered and selected | Selected cipher suite |
|---|---|---|
| 012a | `secp256r1` | `TLS_AES_128_GCM_SHA256` |
| 012b | `X25519MLKEM768` | `TLS_AES_128_GCM_SHA256` |
| 012c | `SecP256r1MLKEM768` | `TLS_AES_128_GCM_SHA256` |
| 012d | `SecP384r1MLKEM1024` | `TLS_AES_128_GCM_SHA256` |
| 012e | `X25519MLKEM768` | `TLS_AES_256_GCM_SHA384` |
| 012f | `SecP384r1MLKEM1024` | `TLS_AES_256_GCM_SHA384` |

The first four runs used the default cipher suite settings. In 012e and 012f I restricted the cipher suite to AES-256-GCM. The `finally` block restores the previous `JAVA_TOOL_OPTIONS` value after each run.

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group secp256r1
```

**012a · secp256r1 with AES-128-GCM**

![012a — secp256r1 with AES-128-GCM](screenshots/012a_secp256r1.jpg)

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group X25519MLKEM768
```

**012b · X25519MLKEM768 with AES-128-GCM**

![012b — X25519MLKEM768 with AES-128-GCM](screenshots/012b_x25519mlkem768.jpg)

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group SecP256r1MLKEM768
```

**012c · SecP256r1MLKEM768 with AES-128-GCM**

![012c — SecP256r1MLKEM768 with AES-128-GCM](screenshots/012c_secp256r1mlkem768.jpg)

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group SecP384r1MLKEM1024
```

**012d · SecP384r1MLKEM1024 with AES-128-GCM**

![012d — SecP384r1MLKEM1024 with AES-128-GCM](screenshots/012d_secp384r1mlkem1024.jpg)

```powershell
$previousOptions = $env:JAVA_TOOL_OPTIONS
try {
    $env:JAVA_TOOL_OPTIONS = "$previousOptions -Djdk.tls.client.cipherSuites=TLS_AES_256_GCM_SHA384"
    .\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group X25519MLKEM768
} finally {
    $env:JAVA_TOOL_OPTIONS = $previousOptions
}
```

**012e · X25519MLKEM768 with AES-256-GCM**

![012e — X25519MLKEM768 with AES-256-GCM](screenshots/012e_aes256_x25519mlkem768.jpg)

```powershell
$previousOptions = $env:JAVA_TOOL_OPTIONS
try {
    $env:JAVA_TOOL_OPTIONS = "$previousOptions -Djdk.tls.client.cipherSuites=TLS_AES_256_GCM_SHA384"
    .\scripts\011_013_jdbc.ps1 @lab -Test 012 -Group SecP384r1MLKEM1024
} finally {
    $env:JAVA_TOOL_OPTIONS = $previousOptions
}
```

**012f · SecP384r1MLKEM1024 with AES-256-GCM**

![012f — SecP384r1MLKEM1024 with AES-256-GCM](screenshots/012f_aes256_secp384r1mlkem1024.jpg)

## Timing

### 013 · Time to open a JDBC connection

[Timing.java](scripts/Timing.java) measures `DriverManager.getConnection`. Each run excluded two warm-up connections and measured ten more. I checked each connection with `SELECT 1 FROM dual` after stopping the timer. JSSE tracing was off during timing, so the table records the requested group. Tests 012a and 012c separately confirm the server selections.

| Run | Requested group | Median (ms) | Min (ms) | Max (ms) |
|---|---|---:|---:|---:|
| 013a | `secp256r1` | 334.03 | 320.13 | 355.72 |
| 013b | `SecP256r1MLKEM768` | 336.25 | 316.09 | 352.50 |
| 013c | `SecP256r1MLKEM768` | 332.82 | 320.67 | 347.60 |
| 013d | `secp256r1` | 331.59 | 317.66 | 351.42 |

I used the median to limit the effect of an occasional slow connection. I then repeated the two configurations in reverse order. The hybrid median was 2.22 ms higher in the first pair and 1.23 ms higher in the second. The medians for the same group varied by 2.44 ms for `secp256r1` and 3.43 ms for `SecP256r1MLKEM768`. These measurements include network and database work, so I cannot isolate the cost of ML-KEM or claim a performance advantage for either group.

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group secp256r1 -Samples 10
```

**013a · Ten connection times with secp256r1**

![013a — Ten connection times with secp256r1](screenshots/013a_classic_performance.jpg)

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group SecP256r1MLKEM768 -Samples 10
```

**013b · Ten connection times with SecP256r1MLKEM768**

![013b — Ten connection times with SecP256r1MLKEM768](screenshots/013b_hybrid_performance.jpg)

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group SecP256r1MLKEM768 -Samples 10
```

**013c · Ten connection times with SecP256r1MLKEM768**

![013c — Ten connection times with SecP256r1MLKEM768](screenshots/013c_hybrid_performance.jpg)

```powershell
.\scripts\011_013_jdbc.ps1 @lab -Test 013 -Group secp256r1 -Samples 10
```

**013d · Ten connection times with secp256r1**

![013d — Ten connection times with secp256r1](screenshots/013d_classic_performance.jpg)

## Signatures

### 014 · Client and server authentication

[014_mtls_signatures.ps1](scripts/014_mtls_signatures.ps1) runs [MtlsSignatures.java](scripts/MtlsSignatures.java) with [LabSetup.java](scripts/LabSetup.java). I left the group list unchanged. The JSSE trace showed TLS 1.3, `X25519MLKEM768` and `TLS_AES_128_GCM_SHA256`. I checked four signature fields in the same connection.

```powershell
.\scripts\014_mtls_signatures.ps1 @lab
```

| Field | What the signature covers | Observed algorithm |
|---|---|---|
| 014a | Server certificate, signed by its issuer | `SHA256withRSA` |
| 014b | Client certificate, signed by its issuer | `SHA256withRSA` |
| 014c | Server `CertificateVerify` during the handshake | `rsa_pss_rsae_sha512` |
| 014d | Client `CertificateVerify` during the handshake | `rsa_pss_rsae_sha512` |

The post-quantum component was part of key establishment. Both endpoints still authenticated with RSA signatures.

**014 · Hybrid key exchange and four RSA signature fields**

![014 — Hybrid key exchange and four RSA signature fields](screenshots/014_mtls_digital_signatures.jpg)

## Desktop

I tried the Windows package without a bundled JDK using Java 25.0.5. Desktop warned that this Java version was not certified. When I continued, startup failed with a Security Manager error before I could connect to the database. I therefore have no TLS result for Desktop with Java 25.

The following screenshots show the working installation with the bundled JDK 17.

### 015a–015c · Oracle SQL Developer Desktop

I used a Cloud Wallet connection. **Help → About** showed version `26.2.0.186`. In **Properties**, `java.version` was `17.0.19`.

**015a · SQL Developer Desktop version and build**

![015a — SQL Developer Desktop version and build](screenshots/015a_sqldeveloper_version.jpg)

**015b · Desktop Java version**

![015b — Desktop Java version](screenshots/015b_sqldeveloper_java.jpg)

In the connected worksheet I ran [015c_sqldeveloper_connection.sql](scripts/015c_sqldeveloper_connection.sql). The session reported `tcps` and JDBC Thin `23.7.0.25.01` in the driver field.

```sql
-- Check the network protocol and client information
-- for the current database session.

SELECT DISTINCT
       SYS_CONTEXT('USERENV', 'NETWORK_PROTOCOL') AS network_protocol,
       client_driver,
       client_version
FROM   v$session_connect_info
WHERE  sid = SYS_CONTEXT('USERENV', 'SID');
```

**015c · Desktop session protocol and driver**

![015c — Desktop session protocol and driver](screenshots/015c_sqldeveloper_connection.jpg)

### 015d · Wireshark

The client offered only TLS 1.2. The server selected `TLS_ECDHE_RSA_WITH_AES_128_GCM_SHA256`. The curve `secp521r1` appeared in the TLS 1.2 `Server Key Exchange` message.

```text
tls.handshake.type == 1 || tls.handshake.type == 2
```

**015d · Desktop handshake overview**

![015d — Desktop handshake overview](screenshots/015d_sqldeveloper_tls_handshake.jpg)

```text
tls.handshake.type == 1
```

**015d1 · ClientHello supported versions**

![015d1 — ClientHello supported versions](screenshots/015d1_sqldeveloper_clienthello.jpg)

```text
tls.handshake.type == 2
```

**015d2 · ServerHello cipher suite**

![015d2 — ServerHello cipher suite](screenshots/015d2_sqldeveloper_serverhello.jpg)

```text
tls.handshake.server_named_curve
```

**015d3 · Server Key Exchange named curve**

![015d3 — Server Key Exchange named curve](screenshots/015d3_sqldeveloper_server_key_exchange.jpg)

## VS Code

### 016a · Editor and extension

I used VS Code `1.150.0` with the Oracle SQL Developer extension for VS Code `26.3.2`.

```powershell
code --version
code --list-extensions --show-versions |
    Select-String 'oracle.sql-developer'
```

**016a · Editor and Oracle extension versions**

![016a — Editor and Oracle extension versions](screenshots/016a_vscode_versions.jpg)

### 016c–016d · Driver and runtime

I used Cloud Wallet and ran the same worksheet query as in 015c, [015c_sqldeveloper_connection.sql](scripts/015c_sqldeveloper_connection.sql). The session reported `tcps` and JDBC Thin `23.26.2.0.0`.

**016c · Extension session protocol and driver**

![016c — Extension session protocol and driver](screenshots/016c_vscode_connection.jpg)

I ran `SHOW JAVA` as a script. The Java home was inside the extension directory and the runtime was `25.0.5.1`.

```sql
SHOW JAVA
```

**016d · Java loaded from the extension directory**

![016d — Java loaded from the extension directory](screenshots/016d_vscode_java.jpg)

### 016e · Wireshark

Two pairs of messages appeared in the capture. I compared frames 6 and 8. The client offered TLS 1.3 and 1.2 with key shares for `X25519MLKEM768` and `x25519`. The server selected TLS 1.3, `X25519MLKEM768` (group 4588) and `TLS_AES_128_GCM_SHA256`.

```text
tls.handshake.type == 1 || tls.handshake.type == 2 || tls.handshake.type == 12
```

**016e · Two ClientHello and ServerHello pairs**

![016e — Two ClientHello and ServerHello pairs](screenshots/016e_vscode_tls_handshake.jpg)

The general filter `tls.handshake.type == 2` shows all ServerHello messages. The narrower filter below shows only those containing group 4588. A different selection would disappear from this view.

```text
tls.handshake.type == 2 && tls.handshake.extensions_key_share_group == 4588
```

**016e1 · Frame 8 — selected TLS version and group**

![016e1 — Frame 8 — selected TLS version and group](screenshots/016e1_vscode_serverhello.jpg)

```text
tls.handshake.type == 1
```

**016e2 · Frame 6 — offered versions and key shares**

![016e2 — Frame 6 — offered versions and key shares](screenshots/016e2_vscode_clienthello.jpg)

## SQLcl with Java 25

[017_sqlcl_java25.ps1](scripts/017_sqlcl_java25.ps1) temporarily sets `JAVA_HOME` and `PATH`, checks the SQLcl runtime with `SHOW JAVA` and restores the previous environment on exit. The script first opens SQLcl without connecting to the database. It runs `SHOW JAVA` and exits. If the reported Java version is 25, the script starts a new SQLcl session for the connection test. The final line repeats the initial Java check.

The screenshots for 017a and 017b show the query result, the TLS summary and the Java version from the initial check. The full command sequences are included below. The same wallet ZIP is used in both tests. In 017a the path is entered in SQLcl. In 017b PowerShell reads it from `$lab.WalletPath`. The labels `010d` and `010c` in the output identify the scripts reused for 017a and 017b respectively.

### 017a · SET CLOUDCONFIG

The wrapper ran 010d. I entered `SET CLOUDCONFIG` manually before `CONNECT`. SQLcl reported Java 25.0.5.1 in the preflight check, but the client still offered only TLS 1.2. The cipher suite matched 010d.

**1. PowerShell**

```powershell
.\scripts\017_sqlcl_java25.ps1 -Lab $lab -Test 017a
```

**2. SQLcl**

I entered the wallet ZIP path directly in SQLcl. The example uses the same wallet as the other tests. The local path can differ from the one shown here.

```sql
SET CLOUDCONFIG C:\db_wallet\Wallet_ADBFRAI.zip
CONNECT APP_DEV@adbfrai_tp
SHOW JDBC
SELECT 'Connection successful' AS result FROM dual;
EXIT
```

**3. Back in PowerShell**

The TLS summary appears after SQLcl closes.

**017a · SQLcl with Java 25 and SET CLOUDCONFIG**

![017a — SQLcl with Java 25 and SET CLOUDCONFIG](screenshots/017a_sqlcl_java25_cloudconfig.jpg)

### 017b · TNS_ADMIN

The wrapper ran 010c. I connected directly with `CONNECT APP_DEV@adbfrai_tp`. The offer included TLS 1.3 and 1.2. The server selected TLS 1.3 with `X25519MLKEM768` and `TLS_AES_128_GCM_SHA256`.

**1. PowerShell**

```powershell
.\scripts\017_sqlcl_java25.ps1 -Lab $lab -Test 017b
```

**2. SQLcl**

The script sets `TNS_ADMIN`, so the first command at `SQL>` is `CONNECT`. This session skips `SET CLOUDCONFIG`.

```sql
CONNECT APP_DEV@adbfrai_tp
SHOW JDBC
SELECT 'Connection successful' AS result FROM dual;
EXIT
```

**3. Back in PowerShell**

The TLS summary appears after SQLcl closes.

**017b · SQLcl with Java 25 and TNS_ADMIN**

![017b — SQLcl with Java 25 and TNS_ADMIN](screenshots/017b_sqlcl_java25_tns_admin.jpg)

## References

- [Oracle SQL Developer 26.2 — Windows packages with and without JDK 17](https://www.oracle.com/database/sqldeveloper/technologies/download/)
- [Oracle SQL Developer 26.2 — Installing and starting SQL Developer](https://docs.oracle.com/en/database/oracle/sql-developer/26.2/rptig/installing-and-starting-sql-developer.html)
- [Oracle Java 21 — Java Secure Socket Extension (JSSE) Reference Guide](https://docs.oracle.com/en/java/javase/21/security/java-secure-socket-extension-jsse-reference-guide.html)
- [Oracle Autonomous AI Database — JDBC Thin connections with a wallet (mTLS)](https://docs.oracle.com/en/cloud/paas/autonomous-database/serverless/adbsb/connect-jdbc-thin-wallet.html)
- [RFC 8446 — TLS 1.3, ServerHello](https://www.rfc-editor.org/rfc/rfc8446.html#section-4.1.3)
- [RFC 8446 — CertificateVerify](https://www.rfc-editor.org/rfc/rfc8446.html#section-4.4.3)
- [IANA — TLS supported groups](https://www.iana.org/assignments/tls-parameters/tls-parameters.xhtml#tls-parameters-8)

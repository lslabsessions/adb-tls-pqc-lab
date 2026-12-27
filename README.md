# Testing TLS 1.3 and Post-Quantum Cryptography with Oracle Autonomous AI Database 26ai

*Comparing SQLcl, JDBC, SQL Developer Desktop and the SQL Developer Extension for VS Code*

I connected to my Oracle Autonomous AI Database 26ai instance in Frankfurt using four clients. I wanted to see which connections negotiated TLS 1.3 and which also used post-quantum cryptography (PQC) during key exchange.

During the TLS handshake, the client and server establish a shared secret to derive the keys that protect the connection. **X25519** is a classical way to establish that secret. **[ML-KEM](https://csrc.nist.gov/pubs/fips/203/final)** is a post-quantum method designed to resist attacks by quantum computers. **ML-KEM-768** is one of its three standard variants.

ML-KEM can be used on its own. In TLS, `MLKEM768` identifies that option. The **hybrid key exchange** [`X25519MLKEM768`](https://datatracker.ietf.org/doc/rfc10024/) combines X25519 and ML-KEM-768 so that the shared secret remains protected as long as at least one of the two methods remains secure.

I saw the difference in SQLcl with Java 25. I opened two connections using the same wallet and ran the same query in each.

```sql
SELECT 'Connection successful' AS result FROM dual;
```

Both sessions returned `Connection successful`. The handshake logs showed how the connections differed.

- In [017a](screenshots/017a_sqlcl_java25_cloudconfig.jpg), I used `SET CLOUDCONFIG` to point SQLcl to the wallet ZIP. The client offered only TLS 1.2.
- In [017b](screenshots/017b_sqlcl_java25_tns_admin.jpg), I used `TNS_ADMIN` to point SQLcl to the extracted wallet files. The server selected TLS 1.3 and `X25519MLKEM768`.

[How I ran the tests and all 36 screenshots](EXECUTION.md) · [Timing](EXECUTION.md#timing) · [Authentication](EXECUTION.md#signatures)

## Results

I left the list of key exchange groups unchanged in the tests below. Each test number links to the screenshot for that result. In 010 I changed the TLS version setting for the second run, keeping the same group list.

| Test | Client and connection settings | Java | TLS | Group observed in the handshake |
|---|---|---|---|---|
| [010](screenshots/010_jdbc_tls_comparison.jpg) | JDBC Thin, original descriptor / TLS 1.3 requested | 21 | 1.3 | `secp256r1` in both runs |
| [010c](screenshots/010c_sqlcl_tns_admin.jpg) | SQLcl Thin, `TNS_ADMIN` | 21 | 1.3 | `secp256r1` |
| [010d](screenshots/010d_sqlcl_thin_cloudconfig.jpg) | SQLcl Thin, `SET CLOUDCONFIG` | 21 | 1.2 | Not shown in the summary |
| [011b](screenshots/011b_jdbc_java25_default.jpg) | JDBC Thin, original descriptor, JDK defaults | 25 | 1.3 | `X25519MLKEM768` |
| [015](screenshots/015d3_sqldeveloper_server_key_exchange.jpg) | Oracle SQL Developer Desktop, Cloud Wallet | 17 | 1.2 | `secp521r1` |
| [016](screenshots/016e1_vscode_serverhello.jpg) | Oracle SQL Developer extension for VS Code, Cloud Wallet | 25 | 1.3 | `X25519MLKEM768` |
| [017a](screenshots/017a_sqlcl_java25_cloudconfig.jpg) | SQLcl Thin, `SET CLOUDCONFIG` | 25 | 1.2 | Not shown in the summary |
| [017b](screenshots/017b_sqlcl_java25_tns_admin.jpg) | SQLcl Thin, `TNS_ADMIN` | 25 | 1.3 | `X25519MLKEM768` |

**TLS 1.3 alone did not tell me whether the connection used ML-KEM.** In 010 and 011b, AES-128-GCM encrypted the data in both connections (`TLS_AES_128_GCM_SHA256`). The group changed from `secp256r1` to `X25519MLKEM768`.

In 011b, 016 and 017b the server selected `X25519MLKEM768`, marked as recommended in the [IANA TLS Supported Groups registry](https://www.iana.org/assignments/tls-parameters/tls-parameters.xhtml#tls-parameters-8). The [JDK 25 release notes](https://www.oracle.com/java/technologies/javase/25all-relnotes.html) list it as the preferred group. In [011b](screenshots/011b_jdbc_java25_default.jpg), Java 25.0.5.1 offered no standalone ML-KEM group, so this test cannot tell me whether the database would accept one.

In [012](EXECUTION.md#java-25) I deliberately offered one group at a time and checked the server’s selection. In [013](EXECUTION.md#timing) I used the same setting for timing with tracing disabled. Those runs show the group I requested. In [014](EXECUTION.md#signatures) the connection used hybrid key exchange and RSA signatures for authentication.

## Java by client

| Client | Where Java came from | What I checked |
|---|---|---|
| SQLcl 26.3.2 | Separate JDKs, 21 and 25 | [SHOW JAVA](screenshots/005c_sqlcl_java_version.jpg) and the [Java 25 check](EXECUTION.md#sqlcl-with-java-25) |
| Direct JDBC Thin | Separate JDKs, 21 and 25 | I chose `java.exe` through `JavaPath`. SQLcl supplied the driver libraries. |
| SQL Developer Desktop 26.2 | Windows packages [with or without JDK 17](https://www.oracle.com/database/sqldeveloper/technologies/download/) | [Java 17.0.19](screenshots/015b_sqldeveloper_java.jpg) worked. [Java 25 failed during startup](EXECUTION.md#desktop), before a connection could be tested. |
| Oracle SQL Developer extension for VS Code 26.3.2 | Bundled JDK 25.0.5.1 | [SHOW JAVA](screenshots/016d_vscode_java.jpg) placed `java.home` inside the extension directory. |

## What I would use

For hybrid key exchange, I would use **SQLcl with Java 25 and `TNS_ADMIN`** or **direct JDBC with the Java 25 defaults**. Both negotiated `X25519MLKEM768` without restricting the group list.

For a graphical client, I would choose **the Oracle SQL Developer extension for VS Code**. With its bundled JDK 25 and a Cloud Wallet connection, it negotiated [TLS 1.3 and `X25519MLKEM768`](screenshots/016e1_vscode_serverhello.jpg) without any changes to the TLS settings. SQL Developer Desktop with its bundled JDK 17 negotiated [TLS 1.2 with `secp521r1`](screenshots/015d3_sqldeveloper_server_key_exchange.jpg). The two clients also used different JDBC driver versions, so the comparison applies to these two configurations.

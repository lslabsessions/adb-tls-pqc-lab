import java.io.*;
import java.nio.file.*;
import java.sql.DriverManager;
import java.util.List;
import java.util.regex.*;
import java.util.zip.*;

// Tests 011 to 014 share the same wallet setup. Tests 011 and 012 also use report()
class LabSetup implements AutoCloseable {
    private final Path dir;
    private final PrintStream original = System.err;
    private final ByteArrayOutputStream trace = new ByteArrayOutputStream();
    private final boolean benchmark;

    // 013 skips tracing to avoid adding work to the timing test
    // 014 also passes true here because MtlsSignatures.java reads its own trace
    LabSetup(boolean benchmark) throws IOException {
        this.benchmark = benchmark;
        if (System.console() == null) throw new IllegalArgumentException("Use an interactive console.");
        if (benchmark && System.getProperty("javax.net.debug") != null)
            throw new IllegalArgumentException("Turn off JSSE debug for timing.");

        // Each run gets a separate folder for the files copied from the wallet ZIP
        dir = Files.createTempDirectory("jdbc-lab-");
        // For 011 and 012, Java writes the TLS handshake to standard error
        // The program keeps these messages in memory until the test ends
        if (!benchmark) {
            System.setProperty("javax.net.debug", "ssl:handshake");
            System.setErr(new PrintStream(trace));
        }
    }

    void openWallet(Path zip, String aliasName, boolean tls13) throws IOException {
        if (!aliasName.matches("[a-zA-Z0-9_.-]+")) throw new IllegalArgumentException("Invalid alias.");
        // The original ZIP stays unchanged. Only the files listed below are copied
        // This test can run without sqlnet.ora
        try (ZipFile z = new ZipFile(zip.toFile())) {
            for (String name : List.of("tnsnames.ora","ojdbc.properties","sqlnet.ora","cwallet.sso")) {
                ZipEntry entry = z.getEntry(name);
                if (entry == null) {
                    if (name.equals("sqlnet.ora")) continue;
                    throw new IllegalArgumentException("Missing " + name);
                }
                try (InputStream in = z.getInputStream(entry)) { Files.copy(in, dir.resolve(name)); }
            }
        }

        // The lab wallet has one service per line in tnsnames.ora
        // For adbfrai_tp, the first match captures the connection details after the equals sign
        Path tns = dir.resolve("tnsnames.ora");
        String text = Files.readString(tns);
        Matcher alias = Pattern.compile("(?im)^[ \\t]*"+Pattern.quote(aliasName)+"[ \\t]*=[ \\t]*(\\([^\\r\\n]+\\))[ \\t]*$").matcher(text);
        if (!alias.find()) throw new IllegalArgumentException("Expected one single-line service alias.");
        String desc = alias.group(1);

        // These positions allow the program to change only the selected service
        int start = alias.start(1), end = alias.end(1);
        // A second match means the alias appears twice. The test also checks for TCPS
        // and the setting that tells the driver to check the server name
        if (alias.find() || !desc.matches("(?i).*\\(\\s*protocol\\s*=\\s*tcps\\s*\\).*")
            || !desc.matches("(?i).*\\(\\s*(ssl|tls)_server_dn_match\\s*=\\s*(yes|on|true)\\s*\\).*"))
            throw new IllegalArgumentException("Expected unique TCPS alias with DN matching.");

        // 011 keeps the original settings. Tests 012, 013 and 014 require TLS 1.3
        // Only the temporary copy of tnsnames.ora changes
        if (tls13) {
            // The test stops if SECURITY is missing or a TLS version rule already exists.
            if (!desc.matches("(?i).*\\(\\s*security\\s*=.*") || desc.matches("(?i).*(ssl|tls)_(disable_)?version\\s*=.*"))
                throw new IllegalArgumentException("Cannot apply version override.");

            // Example for the selected service
            // Before: (SECURITY=(SSL_SERVER_DN_MATCH=YES))
            // After:  (SECURITY=(SSL_VERSION=1.3)(SSL_SERVER_DN_MATCH=YES))
            String changed = desc.replaceFirst("(?i)\\(\\s*security\\s*=", "(SECURITY=(SSL_VERSION=1.3)");
            Files.writeString(tns,text.substring(0,start) + changed + text.substring(end));
        }

        // This property tells the JDBC driver where to find the temporary files
        System.setProperty("oracle.net.tns_admin",dir.toString());
    }

    // These are the settings before the connection opens. The server selection appears in the trace
    void showSettings(String url, String test) throws Exception {
        Class.forName("oracle.jdbc.OracleDriver");
        Class.forName("oracle.security.pki.OracleWallet");
        var driver = DriverManager.getDriver(url);
        System.out.println("Java: " + System.getProperty("java.version"));
        System.out.println("Oracle JDBC: " + driver.getClass().getPackage().getImplementationVersion());
        System.out.println("Descriptor: " + (test.equals("011") ? "original" : "SSL_VERSION=1.3"));
        System.out.println("Test: " + test + " | requested groups: " + System.getProperty("jdk.tls.namedGroups","JDK default"));
    }

    // Java calls close() when the test leaves the try block, even after an error
    // It restores standard error and deletes the temporary files and folder
    public void close() throws IOException {
        System.setErr(original);
        try (var files = Files.list(dir)) {
            for (Path file : files.toList()) Files.deleteIfExists(file);
        }
        Files.delete(dir);
        if (!benchmark) report(trace.toString());
    }

    // The summary comes from the TLS messages that Java logged during the connection
    static void report(String text) {
        String state = "";
        int n = 0;
        for (String line : text.split("\\R")) {
            // A new log entry or the end of a message clears the previous client or server label
            if (line.startsWith("javax.net.ssl|") || line.trim().equals(")")) state = "";
            if (line.contains("Produced ClientHello handshake message")) {
                System.out.println("ClientHello " + (++n));
                state = "client";
            }
            if (line.contains("Consuming ServerHello handshake message")) state = "server";

            // ClientHello lists the TLS versions and groups offered by the client.
            if (state.equals("client") && line.trim().matches("\"(versions|named groups)\"\\s*:.*"))
                System.out.println("Offered " + line.trim().replace("\"",""));

            // ServerHello shows the version, cipher suite and group selected by the server, when present
            if (state.equals("server") && line.trim().matches("\"(cipher suite|named group|selected version)\"\\s*:.*"))
                System.out.println("Server " + line.trim().replace("\"",""));

            // Java logs the negotiated TLS version on a separate line
            Matcher m = Pattern.compile("Negotiated protocol version:\\s*(TLSv[\\d.]+)").matcher(line);
            if (m.find()) System.out.println("Negotiated protocol: " + m.group(1));
        }
        if (n == 0) System.out.println("No JSSE ClientHello detected.");
    }
}

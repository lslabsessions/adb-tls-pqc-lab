// Test 014 reads the Java TLS trace for one JDBC connection with mutual TLS (mTLS)
// It reports the key exchange group and four signature algorithms separately
// A hybrid key exchange alone does not tell us how the client and server signed the handshake

import java.io.*;
import java.nio.file.Path;
import java.sql.*;
import java.util.Arrays;
import java.util.regex.Pattern;

class MtlsSignatures {
    public static void main(String[] args) {
        try {
            // connect() returns the trace. report() checks whether it contains all the expected fields
            if (!report(connect(args))) System.exit(2);
        } catch (Exception | LinkageError e) {
            System.out.println("014 failed: " + e.getClass().getSimpleName());
            if (e instanceof SQLException sql)
                System.out.println("Oracle error code: " + sql.getErrorCode());
            System.exit(1);
        }
    }

    // PowerShell passes the wallet ZIP path, service alias and database user, in that order
    static String connect(String[] args) throws Exception {
        var trace = new ByteArrayOutputStream();
        PrintStream original = System.err;

        // LabSetup(true) skips the usual trace summary. Test 014 reads the trace here
        try (LabSetup setup = new LabSetup(true)) {
            // The last argument requests TLS 1.3 in a temporary copy of tnsnames.ora
            // LabSetup removes the temporary wallet files when the block ends
            setup.openWallet(Path.of(args[0]), args[1], true);

            // Java writes the handshake messages to standard error. This test saves them in memory
            System.setErr(new PrintStream(trace));
            System.setProperty("javax.net.debug", "ssl:handshake");
            String url = "jdbc:oracle:thin:@" + args[1];
            setup.showSettings(url, "014");

            // The password comes from the terminal
            char[] password = System.console().readPassword("Database password: ");
            if (password == null) throw new EOFException();

            // The handshake takes place when JDBC opens the connection
            // The query checks that the database session works
            try (Connection db = DriverManager.getConnection(url, args[2], new String(password));
                 Statement stmt = db.createStatement();
                 ResultSet rs = stmt.executeQuery("select 1 from dual")) {
                if (!rs.next() || rs.getInt(1) != 1) throw new SQLException();
                System.out.println("Connection successful");
            } finally {
                Arrays.fill(password, '\0');
            }
        } finally {
            System.setErr(original);
        }
        return trace.toString();
    }

    // This method reads the first matching value in a message
    // For a certificate chain, it reports the first signature algorithm it finds
    static String field(String block, String name) {
        var pattern = Pattern.compile("\"" + name + "\"\\s*:\\s*\"?([A-Za-z0-9._/-]+)");
        var match = pattern.matcher(block);
        return match.find() ? match.group(1) : "not observed";
    }

    static boolean report(String trace) {
        // One Java trace message can span several lines. Each block keeps those lines together
        String[] blocks = trace.split("(?m)^javax\\.net\\.ssl\\|");
        String[] labels = {"Server cipher suite", "Server named group",
                           "014a Server certificate", "014b Client certificate",
                           "014c Server CertificateVerify", "014d Client CertificateVerify"};
        String[] values = new String[labels.length];

        // A missing field means the trace reader could not find a value
        Arrays.fill(values, "not observed");
        boolean tls13 = false;
        int hellos = 0;
        int clients = 0;

        for (String block : blocks) {
            // The first line identifies the message. The remaining lines contain its details
            String header = block.lines().findFirst().orElse("");
            if (header.contains("Produced ClientHello handshake message")) clients++;
            if (header.contains("Negotiated protocol version: TLSv1.3")) tls13 = true;

            // ServerHello shows the cipher suite and group the server selected from the client offer
            if (header.contains("Consuming ServerHello handshake message")) {
                hellos++;
                values[0] = field(block, "cipher suite");
                values[1] = field(block, "named group");
                continue;
            }

            // 014a and 014b: the issuer signed the server or client certificate
            // 014c and 014d: the server or client signed the handshake in CertificateVerify
            // Consuming means Java received the message. Produced means Java sent it
            int index;
            if (header.contains("Consuming server Certificate ")) index = 2;
            else if (header.contains("Produced client Certificate ")) index = 3;
            else if (header.contains("Consuming CertificateVerify ") ||
                     header.contains("Consuming server CertificateVerify ")) index = 4;
            else if (header.contains("Produced client CertificateVerify ")) index = 5;
            else continue;

            // A second result for the same field would make the summary ambiguous
            if (!values[index].equals("not observed")) {
                System.out.println("Multiple messages for " + labels[index]);
                return false;
            }
            values[index] = field(block, "signature algorithm");
        }

        // The report requires one ClientHello and one ServerHello to avoid mixing connection attempts
        if (clients != 1 || hellos != 1) {
            System.out.printf("ClientHello: %d, ServerHello: %d. Expected one of each.%n", clients, hellos);
            return false;
        }

        // A complete report requires TLS 1.3, the cipher suite, the group and all four signature fields
        System.out.println("TLS 1.3: " + (tls13 ? "confirmed" : "not confirmed"));
        boolean complete = tls13;
        for (int i = 0; i < labels.length; i++) {
            System.out.printf("%-31s %s%n", labels[i], values[i]);
            if (values[i].equals("not observed")) complete = false;
        }
        return complete;
    }
}

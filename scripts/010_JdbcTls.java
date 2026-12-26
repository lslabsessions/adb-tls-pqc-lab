// Java connects directly to the database using JDBC
import java.io.*;
import java.nio.file.*;
import java.sql.*;
import java.util.*;
import java.util.regex.*;
import java.util.zip.*;

class JdbcTls {
    // This method reads the TLS trace one line at a time
    static void report(String text) {
        String state = "";
        int n = 0;
        for (String line : text.split("\\R")) {
            if (line.startsWith("javax.net.ssl|") || line.trim().equals(")")) state = "";

            // ClientHello contains the offer. ServerHello contains the reply
            if (line.contains("Produced ClientHello handshake message")) {
                System.out.println("ClientHello " + (++n));
                state = "client";
            }
            if (line.contains("Consuming ServerHello handshake message")) state = "server";
            if (state.equals("client") && line.trim().matches("\"(versions|named groups)\"\\s*:.*"))
                System.out.println("Offered " + line.trim().replace("\"",""));
            if (state.equals("server") && line.trim().matches("\"(cipher suite|named group|selected version)\"\\s*:.*"))
                System.out.println("Server " + line.trim().replace("\"",""));

            // Java logs the agreed TLS version on a separate line
            Matcher m = Pattern.compile("Negotiated protocol version:\\s*(TLSv[\\d.]+)").matcher(line);
            if (m.find()) System.out.println("Negotiated protocol: " + m.group(1));
        }
        if (n == 0) System.out.println("No JSSE ClientHello detected.");
    }

    static void run(String[] a, Path dir) throws Exception {
        // The wallet files go into a temporary folder
        try (ZipFile z = new ZipFile(a[0])) {
            for (String name : List.of("tnsnames.ora","ojdbc.properties","sqlnet.ora","cwallet.sso")) {
                ZipEntry entry = z.getEntry(name);
                if (entry == null) {
                    if (name.equals("sqlnet.ora")) continue;
                    throw new IOException("Missing " + name);
                }
                try (InputStream in = z.getInputStream(entry)) { Files.copy(in, dir.resolve(name)); }
            }
        }

        // The service alias must appear once, on a single line
        Path tns = dir.resolve("tnsnames.ora");
        String text = Files.readString(tns);
        Matcher alias = Pattern.compile("(?im)^[ \\t]*"+Pattern.quote(a[1])+"[ \\t]*=[ \\t]*(\\([^\\r\\n]+\\))[ \\t]*$").matcher(text);
        if (!alias.find()) throw new IOException("Expected one single-line service alias.");
        String desc = alias.group(1);


        // Locate the start and end of the selected service descriptor
		// Only the selected service will be updated in tnsnames.ora
		// All other services remain unchanged
        int start = alias.start(1), end = alias.end(1);
        if (alias.find() || !desc.matches("(?i).*\\(\\s*protocol\\s*=\\s*tcps\\s*\\).*")
            || !desc.matches("(?i).*\\(\\s*(ssl|tls)_server_dn_match\\s*=\\s*(yes|on|true)\\s*\\).*"))
            throw new IOException("Expected unique TCPS alias with DN matching.");

        // With -Tls13, PowerShell passes 13 as the fourth argument.
        // JDBC uses a temporary copy of tnsnames.ora for this connection.
        // Adding SSL_VERSION=1.3 to that copy forces JDBC to use TLS 1.3.
        // Example for the selected service
        // Before: (SECURITY=(SSL_SERVER_DN_MATCH=YES))
        // After:  (SECURITY=(SSL_VERSION=1.3)(SSL_SERVER_DN_MATCH=YES))
        if (a.length == 4) {
            if (!desc.matches("(?i).*\\(\\s*security\\s*=.*") || desc.matches("(?i).*(ssl|tls)_(disable_)?version\\s*=.*"))
                throw new IOException("Cannot apply version override.");
            String changed = desc.replaceFirst("(?i)\\(\\s*security\\s*=", "(SECURITY=(SSL_VERSION=1.3)");
            Files.writeString(tns,text.substring(0,start) + changed + text.substring(end));
        }

        // JDBC reads the connection settings from this folder
        System.setProperty("oracle.net.tns_admin",dir.toString());
        String url = "jdbc:oracle:thin:@" + a[1];
        Class.forName("oracle.jdbc.OracleDriver");
        Class.forName("oracle.security.pki.OracleWallet");

        // The Java and JDBC versions come from the running program
        System.out.println("Java: " + System.getProperty("java.version"));
        System.out.println("Oracle JDBC: " + DriverManager.getDriver(url).getClass().getPackage().getImplementationVersion());
        // This line only prints the setting. The trace shows the result.
        System.out.println("Descriptor: " + (a.length == 4 ? "SSL_VERSION=1.3" : "original"));

        // The password is entered in the terminal
        Console console = System.console();
        if (console == null) throw new IOException("Use an interactive terminal.");
        char[] password = console.readPassword("Database password: ");
        if (password == null) throw new IOException("Cancelled.");

        // The TLS handshake takes place when JDBC opens the connection
        try (Connection c = DriverManager.getConnection(url,a[2],new String(password));
             Statement s = c.createStatement();
             ResultSet rs = s.executeQuery("select 'Connection successful' from dual")) {
            if (rs.next()) System.out.println(rs.getString(1));
        } finally { Arrays.fill(password,'\0'); }
    }

    // PowerShell passes the wallet path, service alias and user name
    public static void main(String[] args) throws Exception {
        if (args.length < 3 || args.length > 4 || !args[1].matches("[\\w.-]+") ||
            (args.length == 4 && !args[3].equals("13"))) {
            System.out.println("Arguments: wallet.zip alias user [13]"); return;
        }

        // The program saves the TLS trace in memory
        System.setProperty("javax.net.debug","ssl:handshake");
        Path dir = Files.createTempDirectory("jdbc-lab-");
        ByteArrayOutputStream trace = new ByteArrayOutputStream();
        PrintStream original = System.err;
        int code = 0;
        try (PrintStream capture = new PrintStream(trace)) {
            System.setErr(capture);
            run(args,dir);
        } catch (Exception | LinkageError e) {
            code = 1;
            System.out.println("Test failed: " + e.getClass().getSimpleName());
            if (e instanceof SQLException sql) System.out.println("Oracle error code: " + sql.getErrorCode());
            if (e instanceof ClassNotFoundException) System.out.println("Missing class: " + e.getMessage());
            if (e.getClass()==IOException.class) System.out.println(e.getMessage());
            for (Throwable cause=e.getCause();cause!=null;cause=cause.getCause())
                System.out.println("Cause: " + cause.getClass().getSimpleName());
        } finally {
            // The temporary files are removed even if the connection fails
            System.setErr(original);
            try (var files = Files.list(dir)) {
                for (Path f : files.toList()) Files.deleteIfExists(f);
            }
            Files.delete(dir);
            report(trace.toString());
        }
        if (code != 0) System.exit(code);
    }
}

import java.nio.file.Path;
import java.sql.*;
import java.util.Arrays;

// JdbcLab connects directly to the database using JDBC Thin. SQLcl supplies the driver
class JdbcLab {
    public static void main(String[] args) {
        // 011_013_jdbc.ps1 passes these five arguments to Java.
        // For 012 and 013, PowerShell sets the group separately with -Djdk.tls.namedGroups
        Path zip = Path.of(args[0]);
        String alias = args[1];
        String user = args[2];
        String test = args[3];
        int samples = Integer.parseInt(args[4]);

        // Only 013 measures connection times. Tests 011 and 012 record the TLS handshake
        boolean benchmark = test.equals("013");

        // 011 keeps the original connection settings. Tests 012 and 013 require TLS 1.3
        boolean tls13 = !test.equals("011");

        // LabSetup removes the temporary wallet files when this block ends
        // For 011 and 012, it also prints the TLS handshake summary
        try (LabSetup setup = new LabSetup(benchmark)) {
            // For 012 and 013, LabSetup adds SSL_VERSION=1.3 to a temporary copy of tnsnames.ora
            setup.openWallet(zip, alias, tls13);

            // JDBC uses the alias from tnsnames.ora, for example jdbc:oracle:thin:@adbfrai_tp
            String url = "jdbc:oracle:thin:@" + alias;
            setup.showSettings(url, test);

            // Java prompts for the password
            char[] password = System.console().readPassword("Database password: ");
            if (password == null) return;
            try {
                if (benchmark) {
                    // 013 opens two warm-up connections before timing the rest
                    // With -Samples 10, Timing.java opens 12 connections and measures 10
                    Timing.run(url, user, new String(password), samples);
                } else {
                    // 011 and 012 each open one connection and run a query
                    checkConnection(url, user, new String(password));
                }
            } finally {
                Arrays.fill(password, 'X');
            }
        } catch (Exception | LinkageError error) {
            System.out.println("Test failed: " + error.getClass().getSimpleName());
            if (error instanceof SQLException sql)
                System.out.println("Oracle error code: " + sql.getErrorCode());
            if (error instanceof IllegalArgumentException)
                System.out.println(error.getMessage());
            System.exit(1);
        }
    }

    static void checkConnection(String url, String user, String password) throws SQLException {
        // The query confirms that the session works. The trace shows which TLS version was used
        String sql = "select 'Connection successful' from dual";
        try (Connection db = DriverManager.getConnection(url, user, password);
             Statement stmt = db.createStatement();
             ResultSet result = stmt.executeQuery(sql)) {
            if (result.next()) System.out.println(result.getString(1));
        }
    }
}

import java.sql.*;
import java.util.Arrays;
import java.util.Locale;

// Test 013 measures how long JDBC takes to open a connection
class Timing {
    static double connect(String url, String user, String password) throws SQLException {
        long start = System.nanoTime();
        try (Connection db = DriverManager.getConnection(url, user, password)) {
            // The timer stops as soon as the connection opens. One millisecond is 1,000,000 nanoseconds
            double ms = (System.nanoTime() - start) / 1_000_000.0;

            // The query checks that the connection works. Its time is excluded
            try (Statement stmt = db.createStatement();
                 ResultSet result = stmt.executeQuery("select 1 from dual")) {
                if (!result.next() || result.getInt(1) != 1) throw new SQLException("Check failed");
            }

            // Java closes the connection automatically when this method returns
            return ms;
        }
    }

    static void run(String url, String user, String password, int samples) throws SQLException {
        if (samples < 5 || samples > 30) throw new IllegalArgumentException("Use 5 to 30 samples.");

        // The first two connections are warm-ups. Both run the query, but their times are discarded
        for (int i = 0; i < 2; i++) connect(url, user, password);

        // With -Samples 10, the array holds the times for connections 3 to 12
        double[] times = new double[samples];
        for (int i = 0; i < samples; i++) {
            times[i] = connect(url, user, password);
        }

        // The times appear in the order the connections opened, rounded to two decimal places
        System.out.println("JDBC getConnection ms (2 warm-ups excluded), all queries OK");
        for (double ms : times) System.out.printf(Locale.ROOT, "%.2f ", ms);

        // Sorting puts the shortest time first and the longest last
        Arrays.sort(times);

        // With an odd number of samples, the median is the middle value
        int middle = samples / 2;
        double median = times[middle];

        // With an even number, the median is the average of the two middle values
        // For 10 samples, these are the 5th and 6th values (array indexes 4 and 5)
        if (samples % 2 == 0) median = (times[middle - 1] + times[middle]) / 2;

        // n excludes the two warm-ups. The first and last values give the minimum and maximum
        System.out.printf(Locale.ROOT, "%nn=%d  median=%.2f ms  min=%.2f ms  max=%.2f ms%n",
                          samples, median, times[0], times[samples - 1]);
    }
}

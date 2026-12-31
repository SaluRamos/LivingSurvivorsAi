package livingsurvivors;

import zombie.debug.DebugLog;

public final class Main {
    private static final String TAG = "[LivingViewpointTopDown] ";

    private Main() {
    }

    public static void log(String message) {
        DebugLog.log(TAG + message);
    }

    public static void error(String message, Throwable error) {
        DebugLog.log(TAG + "ERROR: " + message);
        if (error != null) {
            error.printStackTrace(System.out);
        }
    }
}

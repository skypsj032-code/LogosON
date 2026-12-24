package com.church.recordmod;

import android.content.Context;
import android.content.Intent;

/**
 * Flutter unified app (logosbox_app): background-service notification taps open the Flutter
 * MainActivity with a clean {@code logoson_route} extra (live / library / player / schedule).
 * The legacy Java-only APK has no Flutter MainActivity, so it keeps its original target.
 */
final class FlutterNotificationRoute {
    static final String EXTRA_ROUTE = "logoson_route";
    private static final String FLUTTER_MAIN = "com.church.logosbox.logosbox_app.MainActivity";
    private static Boolean flutterApp;

    private FlutterNotificationRoute() {}

    static boolean isFlutterApp(Context context) {
        Boolean known = flutterApp;
        if (known == null) {
            try {
                Class.forName(FLUTTER_MAIN, false, context.getClassLoader());
                known = Boolean.TRUE;
            } catch (Throwable missing) {
                known = Boolean.FALSE;
            }
            flutterApp = known;
        }
        return known;
    }

    /** Returns an intent opening Flutter MainActivity at {@code route}, or {@code legacy} unchanged. */
    static Intent open(Context context, String route, Intent legacy) {
        if (!isFlutterApp(context)) return legacy;
        Intent launch = null;
        try {
            launch = context.getPackageManager().getLaunchIntentForPackage(context.getPackageName());
        } catch (RuntimeException ignored) { }
        Intent intent;
        try {
            intent = launch != null ? new Intent(launch) : new Intent().setClassName(context, FLUTTER_MAIN);
        } catch (RuntimeException ignored) {
            return legacy;
        }
        intent.setAction(Intent.ACTION_MAIN);
        intent.addFlags(Intent.FLAG_ACTIVITY_NEW_TASK | Intent.FLAG_ACTIVITY_CLEAR_TOP
            | Intent.FLAG_ACTIVITY_SINGLE_TOP);
        intent.putExtra(EXTRA_ROUTE, route);
        return intent;
    }
}

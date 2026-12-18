package com.church.recordmod;

import android.app.Activity;
import android.graphics.Rect;
import android.os.Build;
import android.view.View;
import android.view.WindowInsets;

/** Hides bottom navigation and reports IME visibility to the host. */
final class ImeChrome {
    private ImeChrome() {}

    static void install(Activity activity, View bottomTabs, View navDivider,
                        java.util.function.BooleanSupplier pipActive,
                        java.util.function.Consumer<Boolean> onImeVisible) {
        View decor = activity.getWindow().getDecorView();
        decor.setOnApplyWindowInsetsListener((v, insets) -> {
            if (pipActive.getAsBoolean()) return v.onApplyWindowInsets(insets);
            // ponytail: The decor already fits system bars and adjustResize fits the IME.
            boolean ime = Build.VERSION.SDK_INT >= 30 ? insets.isVisible(WindowInsets.Type.ime())
                : insets.getSystemWindowInsetBottom() > estimateImeThreshold(v);
            int visibility = ime ? View.GONE : View.VISIBLE;
            if (bottomTabs != null) bottomTabs.setVisibility(visibility);
            if (navDivider != null) navDivider.setVisibility(visibility);
            if (onImeVisible != null) onImeVisible.accept(ime);
            return v.onApplyWindowInsets(insets);
        });
        decor.requestApplyInsets();
    }

    private static int estimateImeThreshold(View root) {
        Rect frame = new Rect();
        root.getWindowVisibleDisplayFrame(frame);
        int screen = root.getRootView().getHeight();
        int navBar = screen > frame.bottom ? screen - frame.bottom : 0;
        return navBar + AppleStyle.dp(root.getContext(), 96);
    }
}

package com.church.recordmod;

import android.app.Activity;
import android.app.AlertDialog;
import android.content.Intent;
import android.os.Bundle;
import android.widget.Toast;

/** Launcher entry points. Recording requires a visible user action. */
public final class ShortcutActivity extends Activity {
    @Override protected void onCreate(Bundle state) {
        AppleStyle.prepareTranslucent(this);
        super.onCreate(state);
        String action = getIntent().getAction();
        if ("com.church.recordmod.shortcut.LIVE".equals(action)) {
            openLive();
        } else if ("com.church.recordmod.shortcut.BULLETIN".equals(action)) {
            guide(ChurchGuideActivity.BULLETINS);
        } else if ("com.church.recordmod.shortcut.NEWS".equals(action)) {
            guide(ChurchGuideActivity.NEWS);
        } else if ("com.church.recordmod.shortcut.RECORD".equals(action)) {
            AppleStyle.dialogBuilder(this,"라이브 음성을 녹음할까요?")
                .setMessage("로고스박스가 방송을 확인하고 휴대폰에서 녹음을 시작해요.")
                .setNegativeButton("취소", null)
                .setPositiveButton("녹음 시작", (dialog, choice) -> {
                    if (ChurchQuickWidget.handleQuickAction(this, new Intent(ChurchQuickWidget.ACTION_AUDIO)))
                        openLive();
                    else Toast.makeText(this, "진행 중인 녹음·녹화를 확인해 주세요.", Toast.LENGTH_SHORT).show();
                }).setOnDismissListener(dialog -> finish()).show();
            return;
        }
        finish();
    }

    private Intent flutterLaunchIntent() {
        Intent launch = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP);
            return launch;
        }
        return new Intent(this, MobileHomeActivity.class).addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP);
    }

    private void openLive() {
        LogosMotion.start(this, flutterLaunchIntent().putExtra("open_tab", "live"));
    }

    private void guide(String screen) {
        String flutterScreen = ChurchGuideActivity.NEWS.equals(screen) ? "news" : "bulletins";
        Intent launch = getPackageManager().getLaunchIntentForPackage(getPackageName());
        if (launch != null) {
            launch.addFlags(Intent.FLAG_ACTIVITY_CLEAR_TOP | Intent.FLAG_ACTIVITY_SINGLE_TOP)
                .putExtra("open_screen", flutterScreen);
            LogosMotion.start(this, launch);
            return;
        }
        LogosMotion.start(this, new Intent(this, ChurchGuideActivity.class).putExtra(ChurchGuideActivity.EXTRA_SCREEN, screen));
    }
}

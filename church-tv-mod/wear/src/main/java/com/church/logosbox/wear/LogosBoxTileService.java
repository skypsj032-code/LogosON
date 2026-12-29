package com.church.logosbox.wear;

import static androidx.wear.protolayout.ColorBuilders.argb;
import static androidx.wear.protolayout.DimensionBuilders.dp;
import static androidx.wear.protolayout.DimensionBuilders.expand;
import static androidx.wear.protolayout.DimensionBuilders.sp;
import static androidx.wear.protolayout.LayoutElementBuilders.FONT_WEIGHT_BOLD;
import static androidx.wear.protolayout.LayoutElementBuilders.HORIZONTAL_ALIGN_CENTER;
import static androidx.wear.protolayout.LayoutElementBuilders.VERTICAL_ALIGN_CENTER;
import static androidx.wear.protolayout.ModifiersBuilders.SEMANTICS_ROLE_BUTTON;

import androidx.annotation.NonNull;
import androidx.concurrent.futures.CallbackToFutureAdapter;
import androidx.wear.protolayout.ActionBuilders;
import androidx.wear.protolayout.LayoutElementBuilders;
import androidx.wear.protolayout.ModifiersBuilders;
import androidx.wear.protolayout.ResourceBuilders;
import androidx.wear.protolayout.TimelineBuilders.Timeline;
import androidx.wear.tiles.RequestBuilders;
import androidx.wear.tiles.TileBuilders.Tile;
import androidx.wear.tiles.TileService;
import com.google.common.util.concurrent.ListenableFuture;
import java.util.Calendar;

public final class LogosBoxTileService extends TileService {
    private static final String RESOURCES_VERSION = "1";
    private static final String LOGO = "logo";
    private static final int TEXT = 0xfffcf4f8;
    private static final int MUTED = 0xffdbc8d2;

    // Official timetable: 매일 새벽 05:10, 주일 1~5부, 수요 1~2부, 금요철야 20:40.
    private static final int[][] WORSHIP_SLOTS = {
        {0, 5, 10},
        {Calendar.SUNDAY, 7, 50},
        {Calendar.SUNDAY, 9, 50},
        {Calendar.SUNDAY, 12, 40},
        {Calendar.SUNDAY, 15, 40},
        {Calendar.SUNDAY, 19, 20},
        {Calendar.WEDNESDAY, 14, 30},
        {Calendar.WEDNESDAY, 19, 10},
        {Calendar.FRIDAY, 20, 40},
    };
    private static final String[] WORSHIP_NAMES = {
        "새벽예배", "주일 1부", "주일 2부", "주일 3부", "주일 4부", "주일 5부",
        "수요 1부", "수요 2부", "금요철야",
    };

    static String nextWorshipSummary(Calendar now) {
        long nowMs = now.getTimeInMillis();
        long bestDiff = Long.MAX_VALUE;
        String bestName = "새벽예배";
        for (int i = 0; i < WORSHIP_SLOTS.length; i++) {
            int dayRule = WORSHIP_SLOTS[i][0];
            int h = WORSHIP_SLOTS[i][1];
            int m = WORSHIP_SLOTS[i][2];
            for (int d = 0; d <= 7; d++) {
                Calendar c = (Calendar) now.clone();
                c.add(Calendar.DAY_OF_YEAR, d);
                c.set(Calendar.HOUR_OF_DAY, h);
                c.set(Calendar.MINUTE, m);
                c.set(Calendar.SECOND, 0);
                c.set(Calendar.MILLISECOND, 0);
                if (dayRule != 0 && c.get(Calendar.DAY_OF_WEEK) != dayRule) continue;
                long diff = c.getTimeInMillis() - nowMs;
                if (diff > 0 && diff < bestDiff) {
                    bestDiff = diff;
                    bestName = WORSHIP_NAMES[i];
                    break;
                }
            }
        }
        long mins = Math.max(1L, (bestDiff + 59_999L) / 60_000L);
        long hours = mins / 60L;
        long rem = mins % 60L;
        String left = hours > 0 ? (rem > 0 ? hours + "시간 " + rem + "분 후" : hours + "시간 후") : (mins + "분 후");
        return "다음 " + bestName + " · " + left;
    }

    @NonNull @Override protected ListenableFuture<Tile> onTileRequest(
            @NonNull RequestBuilders.TileRequest request) {
        LayoutElementBuilders.Row heading = new LayoutElementBuilders.Row.Builder()
            .setVerticalAlignment(VERTICAL_ALIGN_CENTER)
            .addContent(new LayoutElementBuilders.Image.Builder()
                .setResourceId(LOGO).setWidth(dp(24)).setHeight(dp(24)).build())
            .addContent(new LayoutElementBuilders.Spacer.Builder().setWidth(dp(7)).build())
            .addContent(text(R.string.app_name, 15, TEXT))
            .build();
        LayoutElementBuilders.Column controls = new LayoutElementBuilders.Column.Builder()
            .setHorizontalAlignment(HORIZONTAL_ALIGN_CENTER)
            .addContent(heading)
            .addContent(new LayoutElementBuilders.Spacer.Builder().setHeight(dp(4)).build())
            .addContent(text(nextWorshipSummary(Calendar.getInstance()), 11, MUTED))
            .addContent(new LayoutElementBuilders.Spacer.Builder().setHeight(dp(7)).build())
            .addContent(button(WearMainActivity.PANEL_RECORDING, R.string.panel_recording,
                R.string.open_recording_panel, 0xfff5bfd6, 0xff391226))
            .addContent(new LayoutElementBuilders.Spacer.Builder().setHeight(dp(5)).build())
            .addContent(button(WearMainActivity.PANEL_PLAYBACK, R.string.panel_playback,
                R.string.open_playback_panel, 0xff483545, TEXT))
            .build();
        LayoutElementBuilders.Box layout = new LayoutElementBuilders.Box.Builder()
            .setWidth(expand()).setHeight(expand())
            .setHorizontalAlignment(HORIZONTAL_ALIGN_CENTER)
            .setVerticalAlignment(VERTICAL_ALIGN_CENTER)
            .addContent(controls)
            .build();

        // ponytail: Keep the tile static. The controller fetches the phone's state when opened.
        return CallbackToFutureAdapter.getFuture(completer -> {
            completer.set(new Tile.Builder().setResourcesVersion(RESOURCES_VERSION)
                .setTileTimeline(Timeline.fromLayoutElement(layout)).build());
            return "LogosBox tile";
        });
    }

    @NonNull @Override protected ListenableFuture<ResourceBuilders.Resources> onTileResourcesRequest(
            @NonNull RequestBuilders.ResourcesRequest request) {
        return CallbackToFutureAdapter.getFuture(completer -> {
            completer.set(new ResourceBuilders.Resources.Builder().setVersion(RESOURCES_VERSION)
                .addIdToImageMapping(LOGO, new ResourceBuilders.ImageResource.Builder()
                    .setAndroidResourceByResId(new ResourceBuilders.AndroidImageResourceByResId.Builder()
                        .setResourceId(R.drawable.church_launcher_record).build())
                    .build())
                .build());
            return "LogosBox tile resources";
        });
    }

    private LayoutElementBuilders.Box button(String panel, int label, int description,
            int background, int foreground) {
        ActionBuilders.LaunchAction action = new ActionBuilders.LaunchAction.Builder()
            .setAndroidActivity(new ActionBuilders.AndroidActivity.Builder()
                .setPackageName(getPackageName())
                .setClassName(WearMainActivity.class.getName())
                .addKeyToExtraMapping(WearMainActivity.PANEL_EXTRA,
                    new ActionBuilders.AndroidStringExtra.Builder().setValue(panel).build())
                .build())
            .build();
        return new LayoutElementBuilders.Box.Builder()
            .setWidth(dp(132)).setHeight(dp(44))
            .setHorizontalAlignment(HORIZONTAL_ALIGN_CENTER)
            .setVerticalAlignment(VERTICAL_ALIGN_CENTER)
            .setModifiers(new ModifiersBuilders.Modifiers.Builder()
                .setBackground(new ModifiersBuilders.Background.Builder().setColor(argb(background))
                    .setCorner(new ModifiersBuilders.Corner.Builder().setRadius(dp(24)).build()).build())
                .setSemantics(new ModifiersBuilders.Semantics.Builder()
                    .setContentDescription(getString(description)).setRole(SEMANTICS_ROLE_BUTTON).build())
                .setClickable(new ModifiersBuilders.Clickable.Builder().setId(panel).setOnClick(action).build())
                .build())
            .addContent(text(label, 16, foreground))
            .build();
    }

    private LayoutElementBuilders.Text text(int label, int size, int color) {
        return text(getString(label), size, color);
    }

    private LayoutElementBuilders.Text text(String value, int size, int color) {
        return new LayoutElementBuilders.Text.Builder().setText(value)
            .setFontStyle(new LayoutElementBuilders.FontStyle.Builder()
                .setSize(sp(size)).setColor(argb(color)).setWeight(FONT_WEIGHT_BOLD).build())
            .setMaxLines(1).build();
    }
}

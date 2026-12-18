package com.church.recordmod;

import android.content.Context;
import android.content.res.ColorStateList;
import android.graphics.Canvas;
import android.graphics.drawable.Drawable;
import android.graphics.drawable.InsetDrawable;
import android.text.Layout;
import android.view.Gravity;
import android.view.View;
import android.widget.Button;
import android.widget.ImageButton;
import android.widget.ImageView;
import android.widget.TextView;

/** Drawables sized and tinted for the existing Logosbox controls. */
final class LogosIcons {
    private static final int LABEL_ICON_DP = 17;
    enum Icon {
        BACK, CHEVRON, DOWN, CLOSE, MORE, SEARCH, SETTINGS,
        PLAY, PAUSE, STOP, RECORD, MIC, HEADPHONES, DOWNLOAD,
        FULLSCREEN, PIP, LOCK, UNLOCK, UNDO, REDO, CHECK, EDIT, CLOCK, CALENDAR, REPEAT,
        DOCUMENT, NEWS, MINUS, PLUS, DRAG, SKIP_NEXT, REFRESH
    }

    private LogosIcons() {}

    private static Drawable drawable(Context context, Icon icon, int size) {
        int id = context.getResources().getIdentifier(
            "logos_ic_" + icon.name().toLowerCase(java.util.Locale.ROOT), "drawable", context.getPackageName());
        Drawable result = context.getDrawable(id).mutate();
        int pixels = AppleStyle.dp(context, size);
        result.setBounds(0, 0, pixels, pixels);
        return result;
    }

    static void start(TextView view, Icon icon) {
        label(view, icon, false);
    }

    /** Plan A list icon: 36dp monochrome tinted tile (11dp corners) as the leading compound drawable. */
    static void pastelStart(TextView view, Icon icon, int fill, int tint) {
        Context context = view.getContext();
        int size = AppleStyle.dp(context, 36), inset = AppleStyle.dp(context, 8);
        android.graphics.drawable.GradientDrawable tile = AppleStyle.rounded(context, fill, 11);
        Drawable glyph = drawable(context, icon, 20);
        glyph.setTint(tint);
        android.graphics.drawable.LayerDrawable layers =
            new android.graphics.drawable.LayerDrawable(new Drawable[]{tile, glyph});
        layers.setLayerInset(1, inset, inset, inset, inset);
        layers.setBounds(0, 0, size, size);
        view.setCompoundDrawablePadding(AppleStyle.dp(context, 12));
        view.setCompoundDrawablesRelative(layers, null, null, null);
        view.setGravity((view.getGravity() & ~Gravity.VERTICAL_GRAVITY_MASK) | Gravity.CENTER_VERTICAL);
        view.setTag(icon);
    }

    static void end(TextView view, Icon icon) {
        label(view, icon, true);
    }

    private static void label(TextView view, Icon icon, boolean trailing) {
        Drawable image = view.getCompoundDrawablesRelative()[trailing ? 2 : 0];
        if (image != null && view.getTag() == icon) {
            image.setTintList(view.getTextColors());
            return;
        }
        image = drawable(view.getContext(), icon, LABEL_ICON_DP);
        if (view instanceof Button) image = new CenteredIcon(view, image, trailing);
        image.setTintList(view.getTextColors());
        view.setCompoundDrawablePadding(AppleStyle.dp(view.getContext(), 6));
        view.setCompoundDrawablesRelative(trailing ? null : image, null, trailing ? image : null, null);
        view.setTag(icon);
    }

    // TextView centers the label in the remaining width but pins compound drawables to the edges.
    private static final class CenteredIcon extends InsetDrawable {
        private final TextView label;
        private final boolean trailing;

        CenteredIcon(TextView label, Drawable icon, boolean trailing) {
            super(icon, 0);
            this.label = label;
            this.trailing = trailing;
            int size = AppleStyle.dp(label.getContext(), LABEL_ICON_DP);
            setBounds(0, 0, size, size);
        }

        @Override public void draw(Canvas canvas) {
            Layout layout = label.getLayout();
            if (layout == null || (label.getGravity() & Gravity.HORIZONTAL_GRAVITY_MASK) != Gravity.CENTER_HORIZONTAL) {
                super.draw(canvas);
                return;
            }
            float textWidth = 0;
            for (int line = 0; line < layout.getLineCount(); line++) {
                textWidth = Math.max(textWidth, layout.getLineMax(line));
            }
            float offset = Math.max(0, (layout.getWidth() - textWidth) / 2);
            boolean rtl = label.getLayoutDirection() == View.LAYOUT_DIRECTION_RTL;
            int checkpoint = canvas.save();
            canvas.translate(trailing ^ rtl ? -offset : offset, 0);
            super.draw(canvas);
            canvas.restoreToCount(checkpoint);
        }
    }

    static ImageButton button(Context context, Icon icon, String description) {
        ImageButton button = new ImageButton(context);
        button.setBackground(AppleStyle.buttonBackground(context, false));
        button.setStateListAnimator(null);
        button.setPadding(0, 0, 0, 0);
        button.setMinimumWidth(AppleStyle.dp(context, 40));
        button.setMinimumHeight(AppleStyle.dp(context, 40));
        button.setScaleType(ImageView.ScaleType.CENTER);
        button.setImageTintList(AppleStyle.buttonText(false));
        button.setContentDescription(description);
        show(button, icon);
        return button;
    }

    static void show(ImageView view, Icon icon) {
        if (view.getTag() == icon) return;
        view.setImageDrawable(drawable(view.getContext(), icon, 17));
        view.setTag(icon);
    }

    static ImageView image(Context context, Icon icon, int color) {
        ImageView image = new ImageView(context);
        image.setScaleType(ImageView.ScaleType.CENTER);
        image.setImageTintList(ColorStateList.valueOf(color));
        image.setImportantForAccessibility(ImageView.IMPORTANT_FOR_ACCESSIBILITY_NO);
        show(image, icon);
        return image;
    }
}

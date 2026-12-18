package com.church.recordmod;

import android.app.Activity;
import android.graphics.Bitmap;
import android.graphics.BitmapFactory;
import android.graphics.Color;
import android.graphics.Rect;
import android.widget.ImageView;

/** Header wordmark from the original APK {@code intro} asset (not TextView redraw). */
final class LogosWordmark {
    private static Bitmap cachedLight, cachedDark;
    private LogosWordmark() {}

    static void bindHeader(ImageView view, Activity activity) {
        if (view == null || activity == null) return;
        boolean dark = AppleStyle.usesDarkMode(activity);
        Bitmap cached = dark ? cachedDark : cachedLight;
        if (cached != null && !cached.isRecycled()) {
            view.setImageBitmap(cached);
            view.setBackgroundColor(Color.TRANSPARENT);
            view.setScaleType(ImageView.ScaleType.FIT_CENTER);
            view.setAdjustViewBounds(true);
            return;
        }
        int intro = activity.getResources().getIdentifier("intro", "drawable", activity.getPackageName());
        if (intro == 0) return;
        BitmapFactory.Options options = new BitmapFactory.Options();
        options.inScaled = false;
        Bitmap source = BitmapFactory.decodeResource(activity.getResources(), intro, options);
        if (source == null) return;
        Bitmap work = source;
        Bitmap displayed = null;
        try {
            if (!dark) {
                work = lightPixels(source);
                source.recycle();
                source = null;
            }
            Rect bounds = contentBounds(work);
            int w = bounds.width();
            int h = bounds.height();
            if (w <= 0 || h <= 0) return;
            Bitmap cropped = Bitmap.createBitmap(work, bounds.left, bounds.top, w, h);
            displayed = dark ? clearBackdrop(cropped) : cropped;
            if (dark) cachedDark = displayed;
            else cachedLight = displayed;
            view.setImageBitmap(displayed);
            view.setBackgroundColor(Color.TRANSPARENT);
            view.setScaleType(ImageView.ScaleType.FIT_CENTER);
            view.setAdjustViewBounds(true);
        } finally {
            if (work != null && work != displayed && !work.isRecycled()) work.recycle();
        }
    }

    private static Bitmap lightPixels(Bitmap original) {
        int width = original.getWidth(), height = original.getHeight();
        Bitmap output = Bitmap.createBitmap(width, height, Bitmap.Config.ARGB_8888);
        int[] row = new int[width];
        for (int y = 0; y < height; y++) {
            original.getPixels(row, 0, width, 0, y, width, 1);
            for (int x = 0; x < width; x++) row[x] = SplashAppearance.lightPixel(row[x]);
            output.setPixels(row, 0, width, 0, y, width, 1);
        }
        return output;
    }

    /** The source art sits on black. Drop that rectangle so the header canvas shows through. */
    private static Bitmap clearBackdrop(Bitmap bitmap) {
        int w = bitmap.getWidth(), h = bitmap.getHeight();
        int[] pixels = new int[w * h];
        bitmap.getPixels(pixels, 0, w, 0, 0, w, h);
        for (int i = 0; i < pixels.length; i++) {
            int p = pixels[i];
            int r = (p >>> 16) & 255, g = (p >>> 8) & 255, b = p & 255;
            if (Math.max(r, Math.max(g, b)) < 42) pixels[i] = 0;
        }
        Bitmap clear = Bitmap.createBitmap(w, h, Bitmap.Config.ARGB_8888);
        clear.setPixels(pixels, 0, w, 0, 0, w, h);
        if (clear != bitmap) bitmap.recycle();
        return clear;
    }

    private static Rect contentBounds(Bitmap bitmap) {
        int w = bitmap.getWidth(), h = bitmap.getHeight();
        int left = w, top = h, right = -1, bottom = -1;
        int[] row = new int[w];
        for (int y = 0; y < h; y++) {
            bitmap.getPixels(row, 0, w, 0, y, w, 1);
            for (int x = 0; x < w; x++) {
                int p = row[x];
                if (Color.alpha(p) > 16 && Math.max(Color.red(p), Math.max(Color.green(p), Color.blue(p))) > 38) {
                    left = Math.min(left, x);
                    right = Math.max(right, x);
                    top = Math.min(top, y);
                    bottom = Math.max(bottom, y);
                }
            }
        }
        if (right < left) return new Rect(0, 0, w, h);
        return new Rect(left, top, right + 1, bottom + 1);
    }
}
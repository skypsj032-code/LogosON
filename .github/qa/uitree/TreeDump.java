package com.church.recordmod.uitree;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Context;
import android.graphics.Rect;
import android.os.Bundle;
import android.os.SystemClock;
import android.view.accessibility.AccessibilityNodeInfo;

import java.io.File;
import java.io.FileOutputStream;
import java.nio.charset.StandardCharsets;

/**
 * Dumps the active window's accessibility tree immediately, without the
 * one-second quiescence wait that `uiautomator dump` requires.
 *
 * Screens with a playing video, an audio position timer or an active
 * recording timer emit content-change events more often than once a second,
 * so `uiautomator dump` always times out with "could not get idle state" on
 * them. This instrumentation reads the same accessibility tree and writes
 * the same kind of XML that the QA scripts already parse, but takes a
 * snapshot at once and works while those screens are animating.
 *
 * Launch with:
 *   adb shell am instrument -w com.church.recordmod.uitree/.TreeDump
 *
 * Output:
 *   /sdcard/Android/data/com.church.recordmod.uitree/files/qadump.xml
 */
public final class TreeDump extends Instrumentation {
    private static final String FILE_NAME = "qadump.xml";
    private static final int MAX_NODES = 4000;
    private static final long MAX_MILLIS = 8000;
    private Bundle arguments;
    private long startedAt;

    @Override public void onCreate(Bundle arguments) {
        this.arguments = arguments;
        super.onCreate(arguments);
        start();
    }

    @Override public void onStart() {
        startedAt = SystemClock.uptimeMillis();
        Bundle result = new Bundle();
        String error = null;
        StringBuilder xml = new StringBuilder(1 << 16);
        int[] count = new int[]{0};
        try {
            AccessibilityNodeInfo root = null;
            for (int i = 0; i < 20 && root == null; i++) {
                root = getUiAutomation().getRootInActiveWindow();
                if (root == null) Thread.sleep(100);
            }
            if (root != null) appendNode(root, xml, 0, count);
            else error = "no active window root";
        } catch (Throwable failure) {
            error = failure.getClass().getSimpleName() + ": " + failure.getMessage();
        }
        try {
            StringBuilder out = new StringBuilder(xml.length() + 128);
            out.append("<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>");
            out.append("<hierarchy rotation=\"0\" nodes=\"").append(count[0]).append('\"');
            if (error != null) out.append(" error=\"").append(escape(error)).append('\"');
            out.append('>');
            out.append(xml);
            out.append("</hierarchy>");
            File target = outputFile();
            FileOutputStream stream = new FileOutputStream(target);
            try {
                stream.write(out.toString().getBytes(StandardCharsets.UTF_8));
            } finally {
                stream.close();
            }
            result.putString("result", error == null ? "ok" : error);
            result.putString("nodes", String.valueOf(count[0]));
            finish(Activity.RESULT_OK, result);
        } catch (Throwable failure) {
            result.putString("result", "write-error: " + failure);
            finish(Activity.RESULT_CANCELED, result);
        }
    }

    private File outputFile() throws Exception {
        Context context = getTargetContext();
        if (context == null) context = getContext();
        File directory = context.getExternalFilesDir(null);
        if (directory == null) directory = context.getFilesDir();
        if (directory == null) throw new IllegalStateException("no files directory");
        if (!directory.exists() && !directory.mkdirs()) {
            throw new IllegalStateException("cannot create " + directory);
        }
        return new File(directory, FILE_NAME);
    }

    private void appendNode(AccessibilityNodeInfo node, StringBuilder xml,
                            int depth, int[] count) {
        if (node == null || depth > 80 || count[0] >= MAX_NODES) return;
        if ((count[0] & 63) == 0 && SystemClock.uptimeMillis() - startedAt > MAX_MILLIS) return;
        count[0]++;
        Rect bounds = new Rect();
        String text = "";
        String resourceId = "";
        String className = "";
        String packageName = "";
        String description = "";
        try { node.getBoundsInScreen(bounds); } catch (Throwable ignored) {}
        try { text = text(node.getText()); } catch (Throwable ignored) {}
        try { resourceId = text(node.getViewIdResourceName()); } catch (Throwable ignored) {}
        try { className = text(node.getClassName()); } catch (Throwable ignored) {}
        try { packageName = text(node.getPackageName()); } catch (Throwable ignored) {}
        try { description = text(node.getContentDescription()); } catch (Throwable ignored) {}
        xml.append("<node index=\"").append(count[0]).append('"');
        attribute(xml, "text", text);
        attribute(xml, "resource-id", resourceId);
        attribute(xml, "class", className);
        attribute(xml, "package", packageName);
        attribute(xml, "content-desc", description);
        try { attribute(xml, "checkable", String.valueOf(node.isCheckable())); } catch (Throwable ignored) {}
        try { attribute(xml, "checked", String.valueOf(node.isChecked())); } catch (Throwable ignored) {}
        try { attribute(xml, "clickable", String.valueOf(node.isClickable())); } catch (Throwable ignored) {}
        try { attribute(xml, "enabled", String.valueOf(node.isEnabled())); } catch (Throwable ignored) {}
        try { attribute(xml, "focusable", String.valueOf(node.isFocusable())); } catch (Throwable ignored) {}
        try { attribute(xml, "focused", String.valueOf(node.isFocused())); } catch (Throwable ignored) {}
        try { attribute(xml, "scrollable", String.valueOf(node.isScrollable())); } catch (Throwable ignored) {}
        try { attribute(xml, "long-clickable", String.valueOf(node.isLongClickable())); } catch (Throwable ignored) {}
        try { attribute(xml, "password", String.valueOf(node.isPassword())); } catch (Throwable ignored) {}
        try { attribute(xml, "selected", String.valueOf(node.isSelected())); } catch (Throwable ignored) {}
        attribute(xml, "bounds",
            "[" + bounds.left + "," + bounds.top + "][" + bounds.right + "," + bounds.bottom + "]");
        int children = 0;
        try { children = node.getChildCount(); } catch (Throwable ignored) {}
        if (children <= 0) {
            xml.append(" />");
            return;
        }
        xml.append('>');
        for (int i = 0; i < children; i++) {
            AccessibilityNodeInfo child = null;
            try { child = node.getChild(i); } catch (Throwable ignored) {}
            if (child != null) {
                try { appendNode(child, xml, depth + 1, count); } catch (Throwable ignored) {}
            }
        }
        xml.append("</node>");
    }

    private static String text(CharSequence value) {
        return value == null ? "" : value.toString();
    }

    private static void attribute(StringBuilder xml, String name, String value) {
        xml.append(' ').append(name).append("=\"").append(escape(value)).append('"');
    }

    private static String escape(String value) {
        if (value == null) return "";
        StringBuilder out = new StringBuilder(value.length() + 16);
        for (int i = 0; i < value.length(); i++) {
            char c = value.charAt(i);
            switch (c) {
                case '&': out.append("&amp;"); break;
                case '<': out.append("&lt;"); break;
                case '>': out.append("&gt;"); break;
                case '"': out.append("&quot;"); break;
                case '\'': out.append("&apos;"); break;
                case '\n': out.append("&#10;"); break;
                case '\r': break;
                default:
                    if (c >= 0x20 || c == '\t') out.append(c);
                    else if (Character.isHighSurrogate(c) || Character.isLowSurrogate(c)) out.append(c);
                    else out.append(' ');
            }
        }
        return out.toString();
    }
}

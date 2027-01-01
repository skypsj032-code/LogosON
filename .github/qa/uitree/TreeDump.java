package com.church.recordmod.uitree;

import android.app.Activity;
import android.app.Instrumentation;
import android.content.Context;
import android.graphics.Rect;
import android.os.Bundle;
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
    private Bundle arguments;

    @Override public void onCreate(Bundle arguments) {
        this.arguments = arguments;
        super.onCreate(arguments);
        start();
    }

    @Override public void onStart() {
        Bundle result = new Bundle();
        try {
            AccessibilityNodeInfo root = null;
            for (int i = 0; i < 30 && root == null; i++) {
                root = getUiAutomation().getRootInActiveWindow();
                if (root == null) Thread.sleep(100);
            }
            StringBuilder xml = new StringBuilder(1 << 16);
            xml.append("<?xml version='1.0' encoding='UTF-8' standalone='yes' ?>");
            xml.append("<hierarchy rotation=\"0\">");
            if (root != null) appendNode(root, xml, 0, new int[]{0});
            xml.append("</hierarchy>");
            File out = outputFile();
            FileOutputStream stream = new FileOutputStream(out);
            try {
                stream.write(xml.toString().getBytes(StandardCharsets.UTF_8));
            } finally {
                stream.close();
            }
            result.putString("result", "ok");
            result.putString("path", out.getAbsolutePath());
            finish(Activity.RESULT_OK, result);
        } catch (Throwable error) {
            result.putString("result", "error: " + error);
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

    private static void appendNode(AccessibilityNodeInfo node, StringBuilder xml,
                                   int depth, int[] count) {
        if (node == null || depth > 80 || count[0] > 8000) return;
        count[0]++;
        Rect bounds = new Rect();
        node.getBoundsInScreen(bounds);
        xml.append("<node index=\"").append(count[0]).append('"');
        attribute(xml, "text", text(node.getText()));
        attribute(xml, "resource-id", text(node.getViewIdResourceName()));
        attribute(xml, "class", text(node.getClassName()));
        attribute(xml, "package", text(node.getPackageName()));
        attribute(xml, "content-desc", text(node.getContentDescription()));
        attribute(xml, "checkable", String.valueOf(node.isCheckable()));
        attribute(xml, "checked", String.valueOf(node.isChecked()));
        attribute(xml, "clickable", String.valueOf(node.isClickable()));
        attribute(xml, "enabled", String.valueOf(node.isEnabled()));
        attribute(xml, "focusable", String.valueOf(node.isFocusable()));
        attribute(xml, "focused", String.valueOf(node.isFocused()));
        attribute(xml, "scrollable", String.valueOf(node.isScrollable()));
        attribute(xml, "long-clickable", String.valueOf(node.isLongClickable()));
        attribute(xml, "password", String.valueOf(node.isPassword()));
        attribute(xml, "selected", String.valueOf(node.isSelected()));
        attribute(xml, "bounds",
            "[" + bounds.left + "," + bounds.top + "][" + bounds.right + "," + bounds.bottom + "]");
        int children = node.getChildCount();
        if (children == 0) {
            xml.append(" />");
            return;
        }
        xml.append('>');
        for (int i = 0; i < children; i++) {
            AccessibilityNodeInfo child;
            try {
                child = node.getChild(i);
            } catch (RuntimeException ignored) {
                child = null;
            }
            appendNode(child, xml, depth + 1, count);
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

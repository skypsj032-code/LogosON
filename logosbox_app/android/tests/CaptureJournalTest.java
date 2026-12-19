package com.church.logosbox.logosbox_app;

import java.io.IOException;
import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;

public class CaptureJournalTest {
    static void check(boolean result) { if (!result) throw new AssertionError(); }
    static void reject(Work work) throws Exception {
        try { work.run(); throw new AssertionError("Expected rejection"); }
        catch (IOException expected) { }
    }
    interface Work { void run() throws Exception; }
    public static void main(String[] args) throws Exception {
        Path root = Files.createTempDirectory("capture-test");
        Path raw = root.resolve("capture.part");
        Path progress = root.resolve("capture.checkpoint");
        Path recovered = root.resolve("recovered.part");
        CaptureJournal journal = new CaptureJournal(raw, progress, 16);
        check(journal.committedBytes() == 0);
        journal.append(new byte[] {11, 22, 33, 44});
        journal.append(new byte[] {55, 66, 77});
        check(journal.committedBytes() == 7);
        reject(() -> journal.append(new byte[10]));
        Files.write(raw, new byte[] {99, 99}, StandardOpenOption.APPEND);
        CaptureJournal restored = new CaptureJournal(raw, progress, 16);
        check(restored.committedBytes() == 7);
        restored.copyCommittedTo(recovered);
        check(Arrays.equals(Files.readAllBytes(recovered),new byte[] {11,22,33,44,55,66,77}));
        check(Files.size(raw) == 9);
        reject(() -> restored.copyCommittedTo(recovered));
        restored.append(new byte[] {88});
        check(Files.size(raw) == 8);
        check(restored.committedBytes() == 8);
        Files.writeString(progress, "9999999999999999999999999999");
        reject(() -> new CaptureJournal(raw, progress, 16).committedBytes());
        Files.writeString(progress, "12");
        reject(() -> new CaptureJournal(raw, progress, 16).committedBytes());
        Files.writeString(progress, "8");
        Files.createSymbolicLink(root.resolve("symlink.part"), raw);
        reject(() -> new CaptureJournal(root.resolve("symlink.part"), progress, 16).committedBytes());
        System.out.println("CaptureJournal interruption and bounds: 11 checks passed");
    }
}

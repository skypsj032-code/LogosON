package com.church.logosbox.logosbox_app;

import java.nio.file.Files;
import java.nio.file.Path;
import java.nio.file.StandardOpenOption;
import java.util.Arrays;

public class JournalMediaFixture {
    public static void main(String[] args) throws Exception {
        Path folder = Path.of(args[0]);
        Path raw = folder.resolve("video.part");
        Path note = folder.resolve("video.checkpoint");
        Path restored = folder.resolve("restored.ts");
        byte[] complete = Files.readAllBytes(folder.resolve("sample.ts"));
        CaptureJournal capture = new CaptureJournal(raw, note, 8 * 1024 * 1024);
        capture.append(complete);
        Files.write(raw, new byte[] {0, 1, 2, 3, 4}, StandardOpenOption.APPEND);
        new CaptureJournal(raw, note, 8 * 1024 * 1024).copyCommittedTo(restored);
        if (!Arrays.equals(complete, Files.readAllBytes(restored)) || Files.size(raw) != complete.length + 5) {
            throw new AssertionError("Recovery changed the committed media or original");
        }
    }
}

package com.church.logosbox.logosbox_app;

import java.io.IOException;
import java.io.RandomAccessFile;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
import java.nio.file.FileAlreadyExistsException;
import java.nio.file.Files;
import java.nio.file.LinkOption;
import java.nio.file.Path;
import java.nio.file.StandardCopyOption;
import java.nio.file.StandardOpenOption;

/** Checkpoints complete live segments in an app-private staging directory. */
public final class CaptureJournal {
    private final Path raw;
    private final Path checkpoint;
    private final long limit;

    public CaptureJournal(Path raw, Path checkpoint, long limit) {
        if (limit < 1 || raw.equals(checkpoint) || !raw.getParent().equals(checkpoint.getParent())) {
            throw new IllegalArgumentException("Invalid capture paths or limit");
        }
        this.raw = raw;
        this.checkpoint = checkpoint;
        this.limit = limit;
    }

    public synchronized long committedBytes() throws IOException {
        if (Files.isSymbolicLink(raw) || Files.isSymbolicLink(checkpoint)) {
            throw new IOException("Capture contains a symbolic link");
        }
        if (!Files.exists(checkpoint, LinkOption.NOFOLLOW_LINKS)) return 0;
        if (!Files.isRegularFile(checkpoint, LinkOption.NOFOLLOW_LINKS)
                || Files.size(checkpoint) > 19
                || !Files.isRegularFile(raw, LinkOption.NOFOLLOW_LINKS)) {
            throw new IOException("Invalid capture checkpoint");
        }
        try {
            String value = new String(Files.readAllBytes(checkpoint), StandardCharsets.US_ASCII);
            if (!value.matches("[0-9]{1,19}")) throw new IOException("Invalid capture offset");
            long bytes = Long.parseLong(value);
            if (bytes > limit || bytes > Files.size(raw)) throw new IOException("Capture is incomplete");
            return bytes;
        } catch (NumberFormatException e) {
            throw new IOException("Invalid capture offset", e);
        }
    }

    public synchronized void append(byte[] segment) throws IOException {
        long base = committedBytes();
        if (segment.length == 0 || segment.length > limit - base) {
            throw new IOException("Live segment exceeded the capture limit");
        }
        try (RandomAccessFile file = new RandomAccessFile(raw.toFile(), "rw")) {
            // A previous crash can leave the final segment only partly written.
            file.setLength(base);
            file.seek(base);
            file.write(segment);
            file.getFD().sync();
        }
        Path temporary = Files.createTempFile(checkpoint.getParent(), "capture-progress-", ".tmp");
        try {
            try (RandomAccessFile file = new RandomAccessFile(temporary.toFile(), "rw")) {
                file.write(Long.toString(base + segment.length).getBytes(StandardCharsets.US_ASCII));
                file.getFD().sync();
            }
            Files.move(temporary, checkpoint, StandardCopyOption.ATOMIC_MOVE, StandardCopyOption.REPLACE_EXISTING);
        } finally {
            Files.deleteIfExists(temporary);
        }
    }

    public synchronized void copyCommittedTo(Path output) throws IOException {
        long remaining = committedBytes();
        if (remaining == 0) throw new IOException("No complete segment is available");
        boolean created = false;
        try (RandomAccessFile input = new RandomAccessFile(raw.toFile(), "r")) {
            try (OutputStream out = Files.newOutputStream(output, StandardOpenOption.CREATE_NEW)) {
                created = true;
                byte[] buffer = new byte[64 * 1024];
                while (remaining > 0) {
                    int count = input.read(buffer, 0, (int)Math.min(buffer.length, remaining));
                    if (count < 0) throw new IOException("Capture changed during recovery");
                    out.write(buffer, 0, count);
                    remaining -= count;
                }
            }
        } catch (FileAlreadyExistsException e) {
            throw e;
        } catch (IOException e) {
            if (created) Files.deleteIfExists(output);
            throw e;
        }
    }
}

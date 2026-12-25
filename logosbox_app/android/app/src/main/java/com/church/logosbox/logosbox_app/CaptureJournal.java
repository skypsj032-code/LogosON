package com.church.logosbox.logosbox_app;

import java.io.IOException;
import java.io.RandomAccessFile;
import java.io.OutputStream;
import java.nio.charset.StandardCharsets;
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

    private int index;
    private long openedAt = -1;
    private CaptureJournal current;

    private CaptureJournal part(int number) {
        if (number == 0) return this;
        return new CaptureJournal(raw.resolveSibling(raw.getFileName() + "." + number),
                checkpoint.resolveSibling(checkpoint.getFileName() + "." + number), limit);
    }

    /** Only the live writer rotates. Recovery never appends to an old session. */
    public synchronized void appendLive(byte[] data, long now, long maxPartBytes) throws IOException {
        if (current == null) {
            current = this;
            openedAt = now;
        }
        long size = current.committedBytes();
        if (size > 0 && (now - openedAt >= 600_000L || size + data.length > maxPartBytes)) {
            current = part(++index);
            openedAt = now;
        }
        current.append(data);
    }

    /** 5.26.197: total committed bytes across this session and its rotated parts (progress only). */
    public synchronized long committedTotalBytes() throws IOException {
        long total = committedBytes();
        String prefix = checkpoint.getFileName() + ".";
        try (java.nio.file.DirectoryStream<Path> files = Files.newDirectoryStream(checkpoint.getParent())) {
            for (Path file : files) {
                String name = file.getFileName().toString();
                if (!name.startsWith(prefix)) continue;
                String suffix = name.substring(prefix.length());
                if (!suffix.matches("[1-9][0-9]{0,6}")) continue;
                try { total += part(Integer.parseInt(suffix)).committedBytes(); }
                catch (IOException ignored) { }
            }
        }
        return total;
    }

    private void writeCommitted(OutputStream out, byte[] buffer) throws IOException {
        long remaining = committedBytes();
        if (remaining == 0) throw new IOException("No complete segment is available");
        try (RandomAccessFile input = new RandomAccessFile(raw.toFile(), "r")) {
            while (remaining > 0) {
                int count = input.read(buffer, 0, (int)Math.min(buffer.length, remaining));
                if (count < 0) throw new IOException("Capture changed during recovery");
                out.write(buffer, 0, count);
                remaining -= count;
            }
        }
    }

    /** 5.26.197: reports bytes copied so far (throttling is the caller's job). */
    public interface CopyProgress {
        void onCopied(long copiedBytes);
    }

    public synchronized void copyCommittedTo(Path output) throws IOException {
        copyCommittedTo(output, null);
    }

    public synchronized void copyCommittedTo(Path output, CopyProgress progress) throws IOException {
        boolean created = false;
        final long[] copied = {0L};
        try (OutputStream rawOut = Files.newOutputStream(output, StandardOpenOption.CREATE_NEW);
             OutputStream out = progress == null ? rawOut : new OutputStream() {
                 @Override public void write(int b) throws IOException {
                     rawOut.write(b);
                     copied[0]++;
                     try { progress.onCopied(copied[0]); } catch (RuntimeException ignored) { }
                 }
                 @Override public void write(byte[] b, int off, int len) throws IOException {
                     rawOut.write(b, off, len);
                     copied[0] += len;
                     try { progress.onCopied(copied[0]); } catch (RuntimeException ignored) { }
                 }
                 @Override public void flush() throws IOException { rawOut.flush(); }
             }) {
            created = true;
            byte[] buffer = new byte[64 * 1024];
            writeCommitted(out, buffer);
            String prefix = checkpoint.getFileName() + ".";
            int highest = 0;
            try (java.nio.file.DirectoryStream<Path> files = Files.newDirectoryStream(checkpoint.getParent())) {
                for (Path file : files) {
                    String name = file.getFileName().toString();
                    if (!name.startsWith(prefix)) continue;
                    String suffix = name.substring(prefix.length());
                    if (suffix.matches("[1-9][0-9]{0,6}")) highest = Math.max(highest, Integer.parseInt(suffix));
                }
            }
            for (int n = 1; n <= highest; n++) part(n).writeCommitted(out, buffer);
        } catch (IOException e) {
            if (created) Files.deleteIfExists(output);
            throw e;
        }
    }

    /** Called only after successful publication, or explicit discard. */
    public synchronized void clearParts() {
        for (int n = 0; ; n++) {
            CaptureJournal next = part(n);
            if (n > 0 && !Files.exists(next.raw, LinkOption.NOFOLLOW_LINKS)
                    && !Files.exists(next.checkpoint, LinkOption.NOFOLLOW_LINKS)) break;
            next.checkpoint.toFile().delete();
            next.raw.toFile().delete();
        }
    }
}

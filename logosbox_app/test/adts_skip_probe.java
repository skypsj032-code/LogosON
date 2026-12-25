package com.church.logosbox.logosbox_app;

import java.nio.ByteBuffer;
import java.util.Arrays;

/**
 * 5.26.197: mirrors the StreamFinalizer.remux audio decision for grouped ADTS samples:
 * a truncated/corrupt sample in the middle of a recording is skipped, later samples
 * are still written, and a corrupt ADTS length can never stall or overrun the loop.
 */
final class AdtsSkipProbe {
    private static byte[] frame(int payload, boolean crc) {
        int header = crc ? 9 : 7, len = payload + header;
        byte[] b = new byte[len];
        b[0] = (byte) 0xff; b[1] = (byte) (crc ? 0xf0 : 0xf1);
        b[2] = (byte) 0x50; b[3] = (byte) (0x80 | ((len >> 11) & 3));
        b[4] = (byte) (len >> 3); b[5] = (byte) (((len & 7) << 5) | 0x1f);
        b[6] = (byte) 0xfc;
        Arrays.fill(b, header, len, (byte) 0x35);
        return b;
    }

    private static byte[] join(byte[]... parts) {
        int n = 0;
        for (byte[] p : parts) n += p.length;
        byte[] out = new byte[n];
        int at = 0;
        for (byte[] p : parts) { System.arraycopy(p, 0, out, at, p.length); at += p.length; }
        return out;
    }

    private static void check(boolean value, String message) {
        if (!value) throw new AssertionError(message);
    }

    /** Returns frames written from one extractor sample, or -1 when the sample is skipped. */
    static int remuxSample(boolean grouped, byte[] sample, int[] skipped) {
        ByteBuffer buffer = ByteBuffer.wrap(sample);
        int size = sample.length;
        if (grouped && !AdtsFrames.isCompleteSequence(buffer, 0, size)) {
            skipped[0]++;
            return -1;
        }
        int offset = 0, written = 0;
        boolean badFrame = false;
        int guard = 0;
        do {
            if (++guard > 10000) throw new AssertionError("inner loop did not advance");
            int header = 0, frame = size;
            if (grouped) {
                if (offset < 0 || size - offset < 7) { badFrame = true; break; }
                header = AdtsFrames.headerLength(buffer, offset);
                frame = AdtsFrames.frameLength(buffer, offset);
                if (frame <= header || frame > size - offset) { badFrame = true; break; }
            }
            written++;
            offset += frame;
        } while (offset < size);
        if (badFrame) { skipped[0]++; }
        return written;
    }

    public static void main(String[] args) {
        byte[] a = frame(17, false), b = frame(23, true);
        byte[] good = join(a, b);
        byte[] truncated = Arrays.copyOf(good, good.length - 5);
        byte[] damaged = good.clone();
        damaged[a.length] = 0;
        byte[][] stream = {good, truncated, good, damaged, a, good};
        int[] skipped = {0};
        int writtenSamples = 0, writtenFrames = 0;
        boolean grouped = AdtsFrames.isCompleteSequence(ByteBuffer.wrap(stream[0]), 0, stream[0].length);
        check(grouped, "first sample decides grouped ADTS mode");
        for (byte[] sample : stream) {
            int w = remuxSample(grouped, sample, skipped);
            if (w >= 0) { writtenSamples++; writtenFrames += w; }
        }
        check(skipped[0] == 2, "truncated and damaged mid-stream samples are skipped, got " + skipped[0]);
        check(writtenSamples == 4, "samples after the corruption are still remuxed, got " + writtenSamples);
        check(writtenFrames == 7, "good frames kept: 2+2+1+2, got " + writtenFrames);

        // Corrupt length field that claims zero length: must terminate, not loop.
        byte[] zeroLength = a.clone();
        zeroLength[3] = (byte) (zeroLength[3] & ~3); zeroLength[4] = 0; zeroLength[5] = (byte) (zeroLength[5] & 0x1f);
        int[] skipped2 = {0};
        remuxSample(true, zeroLength, skipped2);
        check(skipped2[0] == 1, "zero-length ADTS frame is skipped");

        // Entirely unreadable audio: nothing written, so remux still reports failure (samples == 0).
        int[] skipped3 = {0};
        int kept = 0;
        for (byte[] sample : new byte[][]{truncated, damaged}) if (remuxSample(true, sample, skipped3) >= 0) kept++;
        check(kept == 0 && skipped3[0] == 2, "all-corrupt input writes nothing");
        System.out.println("PASS: 5.26.197 corrupt/truncated ADTS sample skipped mid-stream, remux continues");
    }
}

package com.church.logosbox.logosbox_app;

import java.nio.ByteBuffer;
import java.nio.file.*;

public class MediaPolicyTest {
    static int count;
    static void check(boolean ok) { if (!ok) throw new AssertionError(count); count++; }
    public static void main(String[] args) throws Exception {
        check(MediaPolicy.overlaps(5,4,420,420,10,20,true,true));
        check(!MediaPolicy.overlaps(1,4,420,420,10,20,true,true));
        check(!MediaPolicy.overlaps(5,4,420,425,10,20,true,true));
        check(!MediaPolicy.overlaps(1,1,420,420,10,10,false,true));
        check(MediaPolicy.overlaps(0,1,-1,420,10,10,false,false));
        check(MediaPolicy.complete(123,123,124));
        check(!MediaPolicy.complete(122,123,124));
        check(!MediaPolicy.complete(0,-1,124));
        check(!MediaPolicy.complete(125,-1,124));
        check(MediaPolicy.complete(124,-1,124));
        check(MediaPolicy.clip(1000,2000,3000000));
        check(!MediaPolicy.clip(1000,1100,3000000));
        check(!MediaPolicy.clip(1000,4000,3000000));
        check(!MediaPolicy.clip(-1,1000,3000000));
        check(MediaPolicy.canSave(5,5,"audio"));
        check(!MediaPolicy.canSave(4,5,"audio"));
        check(!MediaPolicy.canSave(0,0,"audio"));
        check(!MediaPolicy.canSave(5,5,"video"));
        check(MediaPolicy.peak(ByteBuffer.wrap(new byte[]{0,-128}))==32768);
        if (args.length > 0) {
            byte[] pcm = Files.readAllBytes(Path.of(args[0]));
            check(pcm.length == 48000 * 2 * 3);
            check(MediaPolicy.peak(ByteBuffer.wrap(pcm,0,80000)) < 10);
            check(MediaPolicy.peak(ByteBuffer.wrap(pcm,100000,80000)) > 1000);
            check(MediaPolicy.peak(ByteBuffer.wrap(pcm,210000,70000)) < 10);
        }
        System.out.println(count + " media, schedule and watch checks passed");
    }
}

package com.church.logosbox.logosbox_app;

import java.io.IOException;
import java.nio.file.*;
import java.util.concurrent.*;
import java.util.concurrent.atomic.AtomicInteger;

class LiveStorageProbe {
    public static void main(String[] args) throws Exception {
        String base = "https://example.org/live/master.m3u8";
        String master = "#EXTM3U\n#EXT-X-MEDIA:TYPE=AUDIO,GROUP-ID=\"main\",NAME=\"Live, KR\",DEFAULT=YES,URI=\"ko/stream.m3u8?x=1,2\"\n"
            + "#EXT-X-STREAM-INF:BANDWIDTH=512000,CODECS=\"avc1,mp4a\",AUDIO=\"main\"\nvideo.m3u8\n";
        assert LiveAudioPlaylist.choose(base,master).equals("https://example.org/live/ko/stream.m3u8?x=1,2");
        assert LiveAudioPlaylist.choose(base,master.replace("\n","\r\n")) != null;
        for (String invalid : new String[]{master.replace("YES","NO"), master.replace("ko/","http://example.org/"),
                master.replace("ko/","//elsewhere.invalid/"),master.replace("AUDIO=\"main\"","AUDIO=\"other\""),
                master + "#EXT-X-SESSION-KEY:METHOD=AES-128\n", master+master,
                "#EXTM3U\n#EXTINF:6,\npart.ts",master.replace("URI=","INVALID=")}) {
            assert LiveAudioPlaylist.choose(base,invalid)==null;
        }
        System.out.println("PASS: 10 HLS audio selection and fallback cases");
        java.time.ZoneId zone = java.time.ZoneId.of("Asia/Seoul");
        long start = java.time.ZonedDateTime.of(2026,12,20,23,30,0,0,zone).toInstant().toEpochMilli();
        for (int n : new int[]{0,15,30,45,60,90,120,180}) assert CapturePlan.valid("church","audio",n);
        assert CapturePlan.valid("cts","video",0);
        assert !CapturePlan.validScheduled("cts","video",0);
        assert CapturePlan.validScheduled("church","audio",60);
        assert CapturePlan.valid("cts","video",181);
        for (int n : new int[]{200,500,1440,Integer.MAX_VALUE}) {
            assert CapturePlan.valid("church","audio",n);
            assert CapturePlan.validScheduled("church","video",n);
        }
        assert !CapturePlan.validScheduled("church","audio",0);
        for (int n : new int[]{1,20,50,70,100,179}) assert CapturePlan.validScheduled("church","video",n);
        assert !CapturePlan.valid("cts","video",-1);
        assert !CapturePlan.conflicts("video",start,0,120,"audio",start,0,120,zone);
        assert CapturePlan.conflicts("audio",start,0,90,"audio",start+89*60000L,0,30,zone);
        assert !CapturePlan.conflicts("audio",start,0,90,"audio",start+90*60000L,0,30,zone);
        assert CapturePlan.conflicts("video",start,64,120,"video",start+169*3600000L,1,30,zone);
        assert !CapturePlan.conflicts("video",start,64,30,"video",start+169*3600000L,1,30,zone);
        System.out.println("PASS: durations, concurrent audio/video, interval boundaries and overnight recurrence");
        long margin = 100L*1024*1024;
        assert MediaPolicy.fits(margin+640,100,100,10);
        assert !MediaPolicy.fits(margin+639,100,100,10);
        assert !MediaPolicy.fits(Long.MAX_VALUE,Long.MAX_VALUE,Long.MAX_VALUE,10);
        assert !MediaPolicy.fits(margin-1,0,0,0);
        System.out.println("PASS: dual storage reserve and overflow");
        var playlist = LiveRecordingPlaylist.parse(java.net.URI.create(base),
            "#EXTM3U\n#EXT-X-MEDIA-SEQUENCE:777\n#EXTINF:4,\nfirst.ts\n#EXTINF:4,\nsecond.ts\n");
        assert playlist.segments().get(1).key().equals("778");
        assert playlist.segments().get(0).uri().toString().equals("https://example.org/live/first.ts");
        Path dir = Files.createTempDirectory("live-test");
        Path raw = dir.resolve("a.part"), mark = dir.resolve("a.checkpoint"), output = dir.resolve("result");
        CaptureJournal writer = new CaptureJournal(raw, mark, 100);
        writer.appendLive(new byte[]{1,2}, 0, 3);
        writer.appendLive(new byte[]{3}, 1, 3);
        writer.appendLive(new byte[]{4}, 2, 3);
        writer.appendLive(new byte[]{5}, 600002, 3);
        assert Files.size(raw) == 3;
        assert Files.size(dir.resolve("a.part.1")) == 1;
        assert Files.size(dir.resolve("a.part.2")) == 1;
        Files.write(dir.resolve("a.part.2"),new byte[]{99}, StandardOpenOption.APPEND);
        Files.write(dir.resolve("a.part.3"),new byte[]{88});
        CaptureJournal recovered = new CaptureJournal(raw, mark, 100);
        recovered.copyCommittedTo(output);
        assert java.util.Arrays.equals(Files.readAllBytes(output), new byte[]{1,2,3,4,5});
        try { recovered.copyCommittedTo(output); throw new AssertionError(); }
        catch (FileAlreadyExistsException expected) { assert Files.size(output)==5; }
        Files.delete(output);
        Files.delete(dir.resolve("a.checkpoint.1"));
        try { recovered.copyCommittedTo(output); throw new AssertionError(); }
        catch (IOException expected) { assert !Files.exists(output); }
        recovered.clearParts();
        Files.delete(dir);
        SharedSegments cache = new SharedSegments(3);
        AtomicInteger loads = new AtomicInteger();
        ExecutorService pool = Executors.newFixedThreadPool(2);
        try {
            SharedSegments.Fetch fetch = () -> {loads.incrementAndGet();return new byte[]{7,8};};
            for (int n=0;n<100;n++) {
                cache.clear();
                CyclicBarrier barrier = new CyclicBarrier(2);
                Callable<byte[]> read = () -> { barrier.await(); return cache.read("same", fetch); };
                Future<byte[]> a = pool.submit(read), b = pool.submit(read);
                assert a.get(2,TimeUnit.SECONDS)==b.get(2,TimeUnit.SECONDS);
            }
            assert loads.get()==100;
            cache.read("other",fetch);
            cache.read("same",fetch);
            assert loads.get()==102;
            try { cache.read("failed",()->{throw new IOException();});throw new AssertionError(); }
            catch(IOException expected) { assert cache.read("failed",fetch)[0]==7; }
            CountDownLatch started = new CountDownLatch(1), stop = new CountDownLatch(1);
            Future<byte[]> first = pool.submit(() -> cache.read("stop", () -> {
                started.countDown();
                try { stop.await(); } catch (InterruptedException e) { throw new IOException(e); }
                throw new IOException("Owner stopped");
            }));
            assert started.await(2, TimeUnit.SECONDS);
            Future<byte[]> second = pool.submit(() -> cache.read("stop",fetch));
            stop.countDown();
            try {first.get(); throw new AssertionError();} catch (ExecutionException expected) {}
            assert second.get(2,TimeUnit.SECONDS)[0]==7;
        } finally {pool.shutdownNow();}
        Path longDir = Files.createTempDirectory("simulated-three-hours");
        Path capture = longDir.resolve("record.part"), index = longDir.resolve("record.checkpoint");
        CaptureJournal session = new CaptureJournal(capture,index,512);
        for(int n=0;n<180;n++) session.appendLive(new byte[]{(byte)n},n*60000L,256);
        assert Files.size(longDir.resolve("record.part.17")) == 10;
        new CaptureJournal(capture,index,512).copyCommittedTo(longDir.resolve("full"));
        byte[] full = Files.readAllBytes(longDir.resolve("full"));
        assert full.length == 180;
        for(int n=0;n<180;n++) assert full[n]==(byte)n;
        session.clearParts();
        Files.delete(longDir.resolve("full"));
        Files.delete(longDir);
        System.out.println("PASS: owner stop, simulated 180 minutes -> 18 parts -> ordered recovery");
        System.out.println("PASS: rotation by size/time, crash recovery, no overwrite, gap rejection, cleanup, 100 paired reads, isolation, eviction and error retry");
    }
}

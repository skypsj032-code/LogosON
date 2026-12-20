package com.church.logosbox.logosbox_app;

import java.io.IOException;
import java.util.LinkedHashMap;
import java.util.concurrent.ExecutionException;
import java.util.concurrent.FutureTask;
import java.util.concurrent.TimeUnit;

/** Shares immutable, complete HLS segments only. No mutable playlist is cached. */
public final class SharedSegments {
    public interface Fetch { byte[] load() throws IOException; }
    private record Entry(byte[] data, long time) {}
    private final LinkedHashMap<String, Entry> recent = new LinkedHashMap<>();
    private final java.util.Map<String, FutureTask<byte[]>> pending = new java.util.HashMap<>();
    private final int budget;
    private int bytes;

    public SharedSegments(int budget) { this.budget = budget; }

    public synchronized void clear() {
        recent.clear();
        bytes = 0;
    }

    private synchronized void remember(String key, byte[] data) {
        if (data.length > budget || data.length == 0) return;
        while (bytes + data.length > budget) {
            bytes -= recent.remove(recent.keySet().iterator().next()).data().length;
        }
        recent.put(key, new Entry(data, System.nanoTime()));
        bytes += data.length;
    }

    public byte[] read(String key, Fetch fetch) throws IOException {
        FutureTask<byte[]> task;
        boolean leader;
        synchronized (this) {
            Entry hit = recent.get(key);
            if (hit != null) {
                if (System.nanoTime() - hit.time() < TimeUnit.SECONDS.toNanos(15)) return hit.data();
                bytes -= recent.remove(key).data().length;
            }
            task = pending.get(key);
            leader = task == null;
            if (leader) {
                task = new FutureTask<>(() -> {
                    byte[] data = fetch.load();
                    if (data.length == 0) throw new IOException("Empty segment");
                    remember(key, data);
                    return data;
                });
                pending.put(key, task);
            }
        }
        try {
            if (leader) task.run();
            return task.get();
        } catch (InterruptedException e) {
            Thread.currentThread().interrupt();
            throw new IOException(e);
        } catch (ExecutionException e) {
            // If the owner stopped, the remaining consumer still has its own connection.
            if (!leader) return fetch.load();
            if (e.getCause() instanceof RuntimeException) throw (RuntimeException)e.getCause();
            if (e.getCause() instanceof Error) throw (Error)e.getCause();
            throw new IOException(e.getCause());
        } finally {
            if (leader) synchronized (this) { pending.remove(key); }
        }
    }
}

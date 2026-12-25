package com.church.logosbox.logosbox_app;

import android.media.MediaCodec;
import android.media.MediaExtractor;
import android.media.MediaFormat;
import android.media.MediaMuxer;
import android.content.Context;
import android.net.Uri;
import java.io.File;
import java.io.IOException;
import java.nio.ByteBuffer;
import java.util.Arrays;
import android.os.SystemClock;

/**
 * Converts unprotected H264/H265 + AAC MPEG-TS recordings to MP4, or extracts
 * their audio to M4A, without re-encoding or using shell commands/FFmpeg.
 * Unsupported codecs are reported to the caller; no DRM/key bypass.
 */
public final class StreamFinalizer {
    private StreamFinalizer() { }

    /** Backward reset threshold: a video PTS this far behind the highest seen PTS starts a new segment. */
    static final long VIDEO_BACKWARD_RESET_US = 1_500_000L;
    /** Forward gap threshold: a video PTS jumping this far ahead (e.g. dropped segments) starts a new segment. */
    static final long VIDEO_FORWARD_GAP_US = 5_000_000L;

    /**
     * 5.26.191: per-track timestamp state for the MP4 remux.
     * Audio keeps the previous monotonic handling. Video (H.264/H.265) keeps
     * decode-order B-frames' presentation timestamps exactly, so the MP4 ctts
     * table preserves presentation order; only genuine segment discontinuities
     * (backward reset > 1.5s behind the highest PTS, or a > 5s forward jump)
     * shift the timeline, and then the new segment resumes right after the
     * highest output PTS written so far.
     */
    static final class PtsTimeline {
        final boolean video;
        final long nominalStep;
        long previousPts = -1L;
        long previousSourcePts;
        boolean hasPreviousSource;
        long firstSourcePts = Long.MIN_VALUE;
        long timeShift;
        long maxSourcePts = Long.MIN_VALUE;
        long maxOutputPts = -1L;

        PtsTimeline(boolean video, long nominalStep) {
            this.video = video;
            this.nominalStep = Math.max(1L, nominalStep);
        }

        long normalize(long sourcePts) {
            if (firstSourcePts == Long.MIN_VALUE) firstSourcePts = sourcePts;
            long pts = sourcePts - firstSourcePts + timeShift;
            if (!video) {
                // Restore a full frame interval for reset/repeated segment PTS.
                if (previousPts >= 0) {
                    long sourceDelta = sourcePts - previousSourcePts;
                    if (sourceDelta <= 0 || pts <= previousPts) {
                        long corrected = previousPts + nominalStep;
                        timeShift += corrected - pts;
                        pts = corrected;
                    }
                }
                previousSourcePts = sourcePts;
                hasPreviousSource = true;
                previousPts = pts;
                return pts;
            }
            boolean discontinuity = false;
            if (maxSourcePts != Long.MIN_VALUE) {
                discontinuity = sourcePts < maxSourcePts - VIDEO_BACKWARD_RESET_US
                        || sourcePts > maxSourcePts + VIDEO_FORWARD_GAP_US;
            }
            if (discontinuity) {
                long resume = (maxOutputPts >= 0 ? maxOutputPts : Math.max(0L, previousPts)) + nominalStep;
                // pts = sourcePts - firstSourcePts + timeShift == resume
                timeShift = resume - sourcePts + firstSourcePts;
                pts = resume;
                maxSourcePts = sourcePts;
            } else if (hasPreviousSource && sourcePts == previousSourcePts && pts <= previousPts) {
                // A literally repeated TS packet: nudge this one sample only,
                // without shifting the rest of the timeline.
                pts = previousPts + 1L;
            }
            // Negative priming timestamps are clamped for this sample only.
            if (pts < 0) pts = 0L;
            if (sourcePts > maxSourcePts) maxSourcePts = sourcePts;
            if (pts > maxOutputPts) maxOutputPts = pts;
            previousSourcePts = sourcePts;
            hasPreviousSource = true;
            previousPts = pts;
            return pts;
        }
    }

    /** 5.26.197: optional save-progress callback (stage label, 0..100 within this stage). */
    public interface ProgressListener {
        void onProgress(String stage, int percent);
    }

    static void report(ProgressListener progress, String stage, int percent) {
        if (progress == null) return;
        try { progress.onProgress(stage, Math.max(0, Math.min(100, percent))); }
        catch (RuntimeException ignored) { }
    }

    private static void appLog(char level, String message, Throwable error) {
        try {
            if (level == 'E') com.church.recordmod.AppLog.e("StreamFinalizer", message, error);
            else com.church.recordmod.AppLog.i("StreamFinalizer", message);
        } catch (Throwable ignored) { }
    }

    public static void remux(File source, File destination, boolean audioOnly)
            throws IOException {
        remux(source,destination,audioOnly,Long.MAX_VALUE);
    }
    public static void remux(File source, File destination, boolean audioOnly, ProgressListener progress)
            throws IOException {
        MediaExtractor extractor = new MediaExtractor();
        try{extractor.setDataSource(source.getAbsolutePath());}
        catch(Exception error){extractor.release();throw new IOException("원본 미디어를 열지 못했습니다",error);}
        remux(extractor,destination,audioOnly,Long.MAX_VALUE,progress,source.length());
    }
    static void remux(File source, File destination, boolean audioOnly, long limitUs)
            throws IOException {
        MediaExtractor extractor = new MediaExtractor();
        try{extractor.setDataSource(source.getAbsolutePath());}
        catch(Exception error){extractor.release();throw new IOException("원본 미디어를 열지 못했습니다",error);}
        remux(extractor,destination,audioOnly,limitUs,null,-1L);
    }
    /** Extract directly from a content URI without copying a large video first. */
    public static void remux(Context context,Uri source,File destination,boolean audioOnly)
            throws IOException {
        MediaExtractor extractor=new MediaExtractor();
        try{extractor.setDataSource(context,source,null);}
        catch(Exception error){extractor.release();throw new IOException("원본 미디어를 열지 못했습니다",error);}
        remux(extractor,destination,audioOnly,Long.MAX_VALUE,null,-1L);
    }
    private static void remux(MediaExtractor extractor,File destination,boolean audioOnly,long limitUs,
            ProgressListener progress,long sourceBytes)
            throws IOException {
        final long startedAtMs=SystemClock.elapsedRealtime();
        MediaMuxer muxer = null;
        boolean started = false;
        boolean sourceHasAudio=false;
        IOException stopError=null;
        try {
            int count = extractor.getTrackCount();
            if (count == 0) throw new IOException("영상/음성 트랙이 없습니다");
            int[] mapped = new int[count];
            Arrays.fill(mapped, -1);
            boolean[] aacTrack=new boolean[count];
            int[] adtsMode=new int[count];
            Arrays.fill(adtsMode,-1);
            AdtsFrames.Timeline[] adtsTimes=new AdtsFrames.Timeline[count];
            int audioCount = 0;
            int videoCount = 0;
            muxer = new MediaMuxer(destination.getAbsolutePath(),
                    MediaMuxer.OutputFormat.MUXER_OUTPUT_MPEG_4);
            for (int i = 0; i < count; i++) {
                MediaFormat format = extractor.getTrackFormat(i);
                String mime = format.getString(MediaFormat.KEY_MIME);
                if (mime == null) continue;
                boolean audio = mime.startsWith("audio/");
                boolean video = mime.startsWith("video/");
                if(audio)sourceHasAudio=true;
                if (audio && "audio/mp4a-latm".equals(mime)) {
                    aacTrack[i]=true;
                    mapped[i] = muxer.addTrack(format);
                    extractor.selectTrack(i);
                    audioCount++;
                } else if (!audioOnly && video
                        && ("video/avc".equals(mime) || "video/hevc".equals(mime)
                        || "video/mp4v-es".equals(mime))) {
                    mapped[i] = muxer.addTrack(format);
                    extractor.selectTrack(i);
                    videoCount++;
                }
            }
            if (audioOnly && audioCount == 0) throw new IOException("AAC 음성 트랙이 없습니다");
            if (!audioOnly && videoCount == 0) throw new IOException("MP4 호환 영상 트랙이 없습니다");
            if (!audioOnly && sourceHasAudio && audioCount == 0)
                throw new IOException("원본 음성 형식을 MP4로 저장할 수 없어 원본을 보관합니다");
            muxer.start();
            started = true;
            ByteBuffer buffer = ByteBuffer.allocateDirect(4 * 1024 * 1024);
            MediaCodec.BufferInfo info = new MediaCodec.BufferInfo();
            long[] nominalStep = new long[count];
            boolean[] videoTrack = new boolean[count];
            // 5.26.197: precomputed once; the per-frame loop must not call getTrackFormat (JNI).
            boolean[] audioTrack = new boolean[count];
            long durationUs = -1L;
            PtsTimeline[] timelines = new PtsTimeline[count];
            Arrays.fill(nominalStep, 23000L); // AAC 1024 samples at 44.1/48kHz
            for(int i=0;i<count;i++){
                if(mapped[i]<0)continue;
                MediaFormat fmt=extractor.getTrackFormat(i);
                String trackMime=fmt.getString(MediaFormat.KEY_MIME);
                if(trackMime!=null && trackMime.startsWith("audio/") &&
                    fmt.containsKey(MediaFormat.KEY_SAMPLE_RATE)){
                    int rate=fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE);
                    if(rate>0){
                        nominalStep[i]=Math.max(1L,1024000000L/rate);
                        adtsTimes[i]=new AdtsFrames.Timeline(rate);
                    }
                }else if(trackMime!=null && trackMime.startsWith("video/") &&
                    fmt.containsKey(MediaFormat.KEY_FRAME_RATE)){
                    int fps=fmt.getInteger(MediaFormat.KEY_FRAME_RATE);
                    if(fps>0)nominalStep[i]=1000000L/fps;
                }
                videoTrack[i]=trackMime!=null && trackMime.startsWith("video/");
                audioTrack[i]=trackMime!=null && trackMime.startsWith("audio/");
                if(fmt.containsKey(MediaFormat.KEY_DURATION)){
                    try{durationUs=Math.max(durationUs,fmt.getLong(MediaFormat.KEY_DURATION));}catch(Exception ignored){}
                }
                timelines[i]=new PtsTimeline(videoTrack[i],nominalStep[i]);
            }
            int samples = 0;
            int skippedBadAudio = 0;
            long bytesRead = 0L;
            long firstSeenPts = Long.MIN_VALUE;
            int lastPercent = -1;
            long lastProgressAt = 0L;
            final String remuxStage = audioOnly ? "녹음 변환 중" : "영상 변환 중";
            appLog('I', "REMUX_START audioOnly="+audioOnly+" tracks="+count+" sourceBytes="+sourceBytes, null);
            report(progress, remuxStage, 0);
            long audioFirstPts=-1,audioLastPts=-1,videoFirstPts=-1,videoLastPts=-1;
            while (true) {
                if(Thread.currentThread().isInterrupted())throw new IOException("음성 준비가 중단되었습니다");
                int originalTrack = extractor.getSampleTrackIndex();
                if (originalTrack < 0) break;
                if (originalTrack >= mapped.length || mapped[originalTrack] < 0) {
                    if (!extractor.advance()) break;
                    continue;
                }
                buffer.clear();
                if ((extractor.getSampleFlags() & MediaExtractor.SAMPLE_FLAG_ENCRYPTED) != 0) {
                    throw new IOException("보호된 방송은 저장할 수 없습니다.");
                }
                int size = extractor.readSampleData(buffer, 0);
                if (size < 0) break;
                if (size == 0) {
                    if (!extractor.advance()) break;
                    continue;
                }
                // A valid decoded sample can have a negative priming timestamp.
                // readSampleData already confirmed this is not end-of-stream.
                long samplePts = extractor.getSampleTime();
                buffer.position(0);buffer.limit(size);
                if(aacTrack[originalTrack]&&adtsMode[originalTrack]<0)
                    adtsMode[originalTrack]=AdtsFrames.isCompleteSequence(buffer,0,size)?1:0;
                boolean grouped=adtsMode[originalTrack]==1;
                // 5.26.197: a truncated/corrupt ADTS packet at an HLS reception-gap
                // boundary must not abort a multi-hour recording; skip that sample only.
                if(grouped&&!AdtsFrames.isCompleteSequence(buffer,0,size)){
                    skippedBadAudio++;
                    if(!extractor.advance())break;
                    continue;
                }
                if(grouped&&adtsTimes[originalTrack]==null)
                    throw new IOException("AAC 샘플 속도를 알 수 없어 원본을 보관합니다");
                int offset=0,index=0;
                boolean badFrame=false;
                do {
                    int header=0,frame=size;
                    if(grouped){
                        // Defensive: never index past the sample or advance by <= 0.
                        if(offset<0||size-offset<7){badFrame=true;break;}
                        header=AdtsFrames.headerLength(buffer,offset);
                        frame=AdtsFrames.frameLength(buffer,offset);
                        if(frame<=header||frame>size-offset){badFrame=true;break;}
                    }
                    long sourcePts=grouped?adtsTimes[originalTrack].adjust(
                        samplePts+index*adtsTimes[originalTrack].step()):samplePts;
                    long pts=timelines[originalTrack].normalize(sourcePts);
                    if(pts<=limitUs-nominalStep[originalTrack]){
                        buffer.position(0);buffer.limit(size);
                        info.set(offset+header,frame-header,pts,extractor.getSampleFlags() & 1);
                        muxer.writeSampleData(mapped[originalTrack],buffer,info);
                        samples++;
                        if(audioTrack[originalTrack]){
                            if(audioFirstPts<0)audioFirstPts=pts;
                            audioLastPts=pts;
                        }else if(videoTrack[originalTrack]){
                            if(videoFirstPts<0)videoFirstPts=pts;
                            videoLastPts=pts;
                        }
                    }
                    offset+=frame;index++;
                }while(offset<size);
                if(badFrame)skippedBadAudio++;
                bytesRead+=size;
                if(progress!=null){
                    int pct=-1;
                    if(firstSeenPts==Long.MIN_VALUE&&samplePts>=0)firstSeenPts=samplePts;
                    if(durationUs>0&&firstSeenPts!=Long.MIN_VALUE&&samplePts>=firstSeenPts)
                        pct=(int)Math.min(99L,(samplePts-firstSeenPts)*100L/durationUs);
                    else if(sourceBytes>0)pct=(int)Math.min(99L,bytesRead*100L/sourceBytes);
                    long now=SystemClock.elapsedRealtime();
                    if(pct>=0&&(lastPercent<0||pct-lastPercent>=5||now-lastProgressAt>=500L)&&pct!=lastPercent){
                        lastPercent=pct;lastProgressAt=now;
                        report(progress,remuxStage,pct);
                    }
                }
                if (!extractor.advance()) break;
            }
            if (samples == 0) throw new IOException("변환할 샘플이 없습니다");
            long audioSpanUs=audioFirstPts>=0&&audioLastPts>=audioFirstPts?audioLastPts-audioFirstPts:-1;
            long videoSpanUs=videoFirstPts>=0&&videoLastPts>=videoFirstPts?videoLastPts-videoFirstPts:-1;
            long deltaUs=(audioLastPts>=0&&videoLastPts>=0)?Math.abs(audioLastPts-videoLastPts):-1;
            java.util.logging.Logger.getLogger("ChurchRecorder").info("REC_AV_SYNC remux audioPts="+audioFirstPts+".."+audioLastPts
                +"us="+audioSpanUs+" videoPts="+videoFirstPts+".."+videoLastPts+"us="+videoSpanUs
                +" endDeltaUs="+deltaUs+" samples="+samples+" skippedBadAudio="+skippedBadAudio);
            appLog('I', "REC_AV_SYNC remux audioOnly="+audioOnly+" audioUs="+audioSpanUs+" videoUs="+videoSpanUs
                +" endDeltaUs="+deltaUs+" samples="+samples+" skippedBadAudio="+skippedBadAudio
                +" elapsedMs="+(SystemClock.elapsedRealtime()-startedAtMs), null);
            report(progress, remuxStage, 100);
        } catch (RuntimeException error) {
            appLog('E', "REMUX_ERROR runtime", error);
            throw new IOException("MP4/M4A 컨테이너 변환 실패: " + error.getMessage(), error);
        } catch (IOException error) {
            appLog('E', "REMUX_ERROR", error);
            throw error;
        } finally {
            extractor.release();
            if (muxer != null) {
                try { if (started) muxer.stop(); }
                catch (Exception ex) {
                    // Previously ignored: could leave a non-playable M4A that
                    // passed the old "larger than 512 bytes" check.
                    stopError=new IOException("M4A/MP4 파일 종료 처리 실패",ex);
                }
                try { muxer.release(); } catch (Exception ignored) { }
            }
        }
        if(stopError!=null)throw stopError;
        if (!destination.isFile() || destination.length() < 512)
            throw new IOException("MP4/M4A 출력 파일이 비어 있습니다");
        verifyPlayable(destination,audioOnly,!audioOnly&&sourceHasAudio);
    }

    /**
     * Safe lossless alternative if an Android device cannot mux a discontinuous
     * live TS into M4A: store its existing AAC access units as playable ADTS
     * .aac frames (no decoder/re-encoder or DRM bypass).
     */
    public static void extractAdtsAac(File source, File destination)throws IOException {
        MediaExtractor extractor=new MediaExtractor();
        try{
            extractor.setDataSource(source.getAbsolutePath());
            int track=-1;
            int sampling=0,channels=0;
            for(int i=0;i<extractor.getTrackCount();i++){
                MediaFormat fmt=extractor.getTrackFormat(i);
                if("audio/mp4a-latm".equals(fmt.getString(MediaFormat.KEY_MIME))){
                    track=i;
                    sampling=fmt.getInteger(MediaFormat.KEY_SAMPLE_RATE);
                    channels=fmt.getInteger(MediaFormat.KEY_CHANNEL_COUNT);
                    break;
                }
            }
            if(track<0)throw new IOException("AAC 오디오 트랙이 없습니다");
            final int[] rates={96000,88200,64000,48000,44100,32000,24000,
                22050,16000,12000,11025,8000,7350};
            int rateIndex=-1;
            for(int i=0;i<rates.length;i++)if(rates[i]==sampling){rateIndex=i;break;}
            if(rateIndex<0||channels<1||channels>7)
                throw new IOException("AAC 샘플 주파수 또는 채널을 지원하지 않습니다");
            extractor.selectTrack(track);
            ByteBuffer buffer=ByteBuffer.allocateDirect(4*1024*1024);
            int written=0;
            try(java.io.FileOutputStream output=new java.io.FileOutputStream(destination)){
                while(true){
                    buffer.clear();
                    int size=extractor.readSampleData(buffer,0);
                    if(size<0)break;
                    if(size==0){if(!extractor.advance())break;continue;}
                    buffer.position(0);buffer.limit(size);
                    boolean alreadyAdts=AdtsFrames.isCompleteSequence(buffer,0,size);
                    if(!alreadyAdts&&size>8191-7)
                        throw new IOException("AAC 프레임이 너무 큽니다");
                    int frame=size+7;
                    byte[] header=new byte[7];
                    header[0]=(byte)0xff;
                    header[1]=(byte)0xf1;
                    header[2]=(byte)((1<<6)|(rateIndex<<2)|(channels>>2));
                    header[3]=(byte)(((channels&3)<<6)|((frame>>11)&3));
                    header[4]=(byte)((frame>>3)&255);
                    header[5]=(byte)(((frame&7)<<5)|0x1f);
                    header[6]=(byte)0xfc;
                    if(!alreadyAdts)output.write(header);
                    byte[] payload=new byte[size];
                    buffer.position(0);
                    buffer.get(payload);
                    output.write(payload);
                    written++;
                    if(!extractor.advance())break;
                }
            }
            if(written<2)throw new IOException("녹음된 AAC 샘플이 부족합니다");
        }catch(IOException ex){throw ex;}
        catch(Exception ex){throw new IOException("원본 AAC 음성 분리 실패",ex);}
        finally{try{extractor.release();}catch(Exception ignored){}}
        verifyPlayable(destination,true);
    }

    /** Verify that the completed container has readable encoded samples.
     * This catches M4A files with an MP4 header but no playable audio track.
     */
    public static void verifyPlayable(File file,boolean audioOnly) throws IOException {
        verifyPlayable(file,audioOnly,false);
    }
    public static boolean hasTrack(File file,String prefix)throws IOException{
        MediaExtractor extractor=new MediaExtractor();
        try{
            extractor.setDataSource(file.getAbsolutePath());
            for(int i=0;i<extractor.getTrackCount();i++){
                String mime=extractor.getTrackFormat(i).getString(MediaFormat.KEY_MIME);
                if(mime!=null&&mime.startsWith(prefix))return true;
            }
            return false;
        }catch(IOException error){throw error;}
        catch(Exception error){throw new IOException("원본 트랙을 확인하지 못했습니다",error);}
        finally{extractor.release();}
    }
    /** Checks encoded data; it does not claim device-specific decoding succeeded. */
    public static void verifyPlayable(File file,boolean audioOnly,boolean requireAudio) throws IOException {
        MediaExtractor check=new MediaExtractor();
        boolean foundAudio=false,foundVideo=false;
        try{
            check.setDataSource(file.getAbsolutePath());
            int count=check.getTrackCount();
            for(int i=0;i<count;i++){
                MediaFormat format=check.getTrackFormat(i);
                String mime=format.getString(MediaFormat.KEY_MIME);
                if(mime==null)continue;
                boolean wanted=mime.startsWith("audio/")||(!audioOnly&&mime.startsWith("video/"));
                if(!wanted)continue;
                check.selectTrack(i);
                check.seekTo(0,MediaExtractor.SEEK_TO_CLOSEST_SYNC);
                ByteBuffer buf=ByteBuffer.allocateDirect(4*1024*1024);
                int sampleSize=check.readSampleData(buf,0);
                if(sampleSize<=0)
                    throw new IOException("미디어 트랙은 있으나 재생할 샘플이 없습니다");
                buf.position(0);buf.limit(sampleSize);
                String filename=file.getName().toLowerCase(java.util.Locale.US);
                if("audio/mp4a-latm".equals(mime)&&
                    (filename.endsWith(".m4a")||filename.endsWith(".mp4"))&&
                    AdtsFrames.isCompleteSequence(buf,0,sampleSize))
                    throw new IOException("AAC 데이터가 MP4에 맞지 않아 원본을 보관합니다");
                if(mime.startsWith("audio/"))foundAudio=true;
                if(mime.startsWith("video/"))foundVideo=true;
                check.unselectTrack(i);
            }
            if(audioOnly&&!foundAudio)
                throw new IOException("M4A 파일에 재생 가능한 음성 트랙이 없습니다");
            if(!audioOnly&&!foundVideo)
                throw new IOException("MP4 파일에 재생 가능한 영상 트랙이 없습니다");
            if(!audioOnly&&requireAudio&&!foundAudio)
                throw new IOException("원본에 있던 음성 트랙이 저장본에 없습니다");
        }catch(IOException ex){throw ex;}
        catch(Exception ex){
            throw new IOException("저장된 MP4/M4A를 다시 열어 검증하지 못했습니다",ex);
        }finally{
            try{check.release();}catch(Exception ignored){}
        }
    }
}

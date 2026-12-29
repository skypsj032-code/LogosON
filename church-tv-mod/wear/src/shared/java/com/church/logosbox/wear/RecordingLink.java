package com.church.logosbox.wear;

public final class RecordingLink {
    public static final String PATH = "/logosbox/recording";
    public static final String CAPTURE_STATE_PATH = "/logosbox/capture-state";
    public static final String CAPTURE_ACTIVE = "active";
    public static final String CAPTURE_UPDATED = "updated";
    public static final long CAPTURE_STATE_TTL_MS = 30 * 60_000L;
    public static final String PHONE = "logosbox_phone_recording";
    public static final String STATUS = "status";
    public static final String START = "start";
    public static final String SAVE = "save:";
    public static final String DISCARD = "discard:";
    public static final String PAUSE = "pause";
    public static final String RESUME = "resume";
    public static final String BACK = "back";
    public static final String FORWARD = "forward";
    public static final String SPEED = "speed";
    public static final String VOL_UP = "vol:up";
    public static final String VOL_DOWN = "vol:down";
    public static final String SAVED = "saved";
    public static final String DELETE = "delete:";
    public static final String IDLE = "idle";
    public static final String AUDIO = "audio";
    public static final String VIDEO = "video";
    public static final String FINISHING = "finishing";

    private RecordingLink() {}
}

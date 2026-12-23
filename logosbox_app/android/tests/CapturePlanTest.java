package com.church.logosbox.logosbox_app;
public class CapturePlanTest {
    static int checks;
    static void check(boolean ok) { if (!ok) throw new AssertionError(); checks++; }
    public static void main(String[] args) {
        for (String s : new String[]{"church","cts"})
            for (String k : new String[]{"audio","video"})
                for (int n : new int[]{15,30,45,60}) check(CapturePlan.valid(s,k,n));
        check(!CapturePlan.valid("other","audio",30));
        check(!CapturePlan.valid("cts","mic",30));
        check(CapturePlan.valid("cts","video",0));
        check(!CapturePlan.validScheduled("cts","video",0));
        check(!CapturePlan.valid("cts","video",-1));
        check(!CapturePlan.valid("church","audio",61));
        long t = 1800000000000L;
        check(CapturePlan.decision(t,t,t,false).equals("start"));
        check(CapturePlan.decision(t,t,t,true).equals("busy"));
        check(CapturePlan.decision(t,t,t+300000,false).equals("late"));
        check(CapturePlan.decision(t,t,t-1,false).equals("ignore"));
        check(CapturePlan.decision(0,t,t,false).equals("ignore"));
        check(CapturePlan.decision(t,t-1,t,false).equals("ignore"));
        System.out.println(checks + " capture checks passed");
    }
}

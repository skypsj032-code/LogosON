package com.church.recordmod;

public final class ThemePaletteTest {
    private static double luminance(int c){
        double r=channel((c>>16)&255),g=channel((c>>8)&255),b=channel(c&255);
        return .2126*r+.7152*g+.0722*b;
    }
    private static double channel(int c){
        double n=c/255.0;return n<=.04045?n/12.92:Math.pow((n+.055)/1.055,2.4);
    }
    private static void readable(int fg,int bg,String what){
        double a=luminance(fg),b=luminance(bg);
        double ratio=(Math.max(a,b)+.05)/(Math.min(a,b)+.05);
        if(ratio<4.5)throw new AssertionError(what+" contrast "+ratio);
    }
    private static void distinct(int first,int second,String what){
        distinct(first,second,what,1.15);
    }
    private static void distinct(int first,int second,String what,double minimum){
        double a=luminance(first),b=luminance(second);
        double ratio=(Math.max(a,b)+.05)/(Math.min(a,b)+.05);
        if(ratio<minimum)throw new AssertionError(what+" separation "+ratio);
    }
    public static void main(String[] args){
        for(boolean dark:new boolean[]{false,true}){
            ThemePalette p=ThemePalette.forDark(dark);
            readable(p.ink,p.canvas,"primary text on background");
            readable(p.ink,p.surface,"primary text on card");
            readable(p.secondary,p.surface,"secondary text on card");
            readable(p.guideOnCanvas,p.canvas,"live guidance on background");
            readable(p.accent,p.softRed,"accent on highlight");
            readable(0xffffffff,ThemePalette.BRAND,"primary action");
            readable(0xffffffff,p.primaryFill,"white on primary button");
            readable(p.ink,p.control,"secondary control text");
            distinct(p.surface,p.canvas,"card and page",1.20);
            distinct(p.cardBorder,p.surface,"card border and card",1.50);
            distinct(p.separator,p.surface,"row separator and card",1.35);
            distinct(p.control,p.surface,"control and card");
            distinct(p.control,p.canvas,"control and page");
            double borderRatio=(Math.max(luminance(p.controlBorder),luminance(p.canvas))+.05)/
                (Math.min(luminance(p.controlBorder),luminance(p.canvas))+.05);
            if(borderRatio<3.0)throw new AssertionError("control border contrast "+borderRatio);
        }
        System.out.println("THEME_PALETTE_CONTRAST_PASS");
    }
}

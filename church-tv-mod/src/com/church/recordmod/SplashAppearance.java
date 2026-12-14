package com.church.recordmod;

final class SplashAppearance {
    private SplashAppearance(){}
    static int background(boolean dark){
        return dark?0xff101014:ThemePalette.forDark(false).canvas;
    }
    static String systemTheme(String mode){
        return "light".equals(mode)?"LogosboxSplashLight":
            "dark".equals(mode)?"LogosboxSplashDark":"LogosboxSplashAutomatic";
    }
    /** Lift the original black logo background while preserving red and white artwork. */
    static int lightPixel(int value){
        int a=(value>>>24)&255,r=(value>>>16)&255,g=(value>>>8)&255,b=value&255;
        int maximum=Math.max(r,Math.max(g,b));
        int alpha=(a*maximum+127)/255;
        if(alpha==0)return 0;
        boolean red=r>g+20 && r>b+20 && r*2>g*3;
        int foreground=red?ThemePalette.BRAND:ThemePalette.LIGHT_INK;
        return (alpha<<24)|(foreground&0x00ffffff);
    }
}

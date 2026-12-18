package com.church.recordmod;

public final class SplashAppearanceTest {
    private static void same(int expected,int value,String description){
        if(expected!=value)throw new AssertionError(description+": expected "+
            Integer.toHexString(expected)+" got "+Integer.toHexString(value));
    }
    public static void main(String[] args){
        if(!"LogosboxSplashAutomatic".equals(SplashAppearance.systemTheme("system")) ||
           !"LogosboxSplashAutomatic".equals(SplashAppearance.systemTheme(null)) ||
           !"LogosboxSplashLight".equals(SplashAppearance.systemTheme("light")) ||
           !"LogosboxSplashDark".equals(SplashAppearance.systemTheme("dark")))
            throw new AssertionError("Saved theme must choose the matching Android splash theme");
        same(ThemePalette.forDark(false).canvas,SplashAppearance.background(false),"light background");
        same(ThemePalette.forDark(true).canvas,SplashAppearance.background(true),"dark background");
        same(0,SplashAppearance.lightPixel(0xff000000),"black background is transparent");
        same(ThemePalette.LIGHT_INK,SplashAppearance.lightPixel(0xffffffff),"white lettering becomes dark");
        same(ThemePalette.BRAND,SplashAppearance.lightPixel(0xffff0020),"red mark keeps the brand color");
        same(0x80000000|(ThemePalette.LIGHT_INK&0x00ffffff),
            SplashAppearance.lightPixel(0xff808080),"antialiasing is retained");
        same(0,SplashAppearance.lightPixel(0x00ffffff),"transparent pixel remains transparent");
        System.out.println("SPLASH_APPEARANCE_PASS");
    }
}

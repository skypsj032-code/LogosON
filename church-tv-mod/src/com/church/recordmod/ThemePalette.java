package com.church.recordmod;

/** Accessible surfaces and text colors shared by the native app screens. */
final class ThemePalette {
    static final int BRAND=0xffb51e3b;
    static final int LIGHT_INK=0xff2d2438;
    static final int LIGHT_ACCENT=0xff4a5bc4;
    final int canvas,surface,ink,secondary,tertiary,separator,accent,softRed,green;
    final int guideOnCanvas;
    final int control,controlBorder;
    private ThemePalette(int canvas,int surface,int ink,int secondary,int tertiary,
                         int separator,int accent,int softRed,int green,int guideOnCanvas,
                         int control,int controlBorder){
        this.canvas=canvas;this.surface=surface;this.ink=ink;
        this.secondary=secondary;this.tertiary=tertiary;this.separator=separator;
        this.accent=accent;this.softRed=softRed;this.green=green;this.guideOnCanvas=guideOnCanvas;
        this.control=control;this.controlBorder=controlBorder;
    }
    static ThemePalette forDark(boolean dark){
        return dark?
            new ThemePalette(0xff0d0a12,0xff3d3249,0xfff5f1f6,0xffcdbfd4,
                0xffb3a8b8,0xff5f4f6e,0xffffbac4,0xff47222f,0xff8bddaf,0xffd8d0dc,
                0xff52445f,0xff9c8ca8):
            new ThemePalette(0xffe9d8d2,0xffffffff,LIGHT_INK,0xff5d4f63,
                0xff736779,0xffd3bab2,LIGHT_ACCENT,0xfffbdce6,0xff146449,0xff4a3f52,
                0xffdbc4bd,0xff6b5c73);
    }
}

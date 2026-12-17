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
            new ThemePalette(0xff14101a,0xff332a3d,0xfff5f1f6,0xffcdbfd4,
                0xffb3a8b8,0xff4d4059,0xffffbac4,0xff47222f,0xff8bddaf,0xffd8d0dc,
                0xff453a52,0xff8a7c96):
            new ThemePalette(0xfff3e7e4,0xffffffff,LIGHT_INK,0xff5d4f63,
                0xff736779,0xffe2d2ce,LIGHT_ACCENT,0xfffbdce6,0xff146449,0xff4a3f52,
                0xffe7d8d5,0xff7d6f83);
    }
}

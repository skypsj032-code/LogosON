package com.church.recordmod;

/** Accessible surfaces and text colors shared by the native app screens. */
final class ThemePalette {
    static final int BRAND=0xffb51e3b;
    static final int LIGHT_INK=0xff172643;
    static final int LIGHT_ACCENT=0xff234bce;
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
            new ThemePalette(0xff101014,0xff2a2a32,0xfff5f6f8,0xffc4c6d0,
                0xffaeb1bc,0xff3a3b44,0xffffbac4,0xff3a2430,0xff8bddaf,0xffd8d9e2,
                0xff3a3c46,0xff8b8d98):
            new ThemePalette(0xffe7e9ee,0xffffffff,LIGHT_INK,0xff4d5870,
                0xff5c677c,0xffd0d4de,LIGHT_ACCENT,0xfffdebf0,0xff146449,0xff3c4860,
                0xffc5d0e2,0xff5c6a84);
    }
}

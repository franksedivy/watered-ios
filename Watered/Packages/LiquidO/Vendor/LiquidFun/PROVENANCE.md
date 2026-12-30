# LiquidFun source

Source: https://github.com/google/liquidfun
Revision: `7f20402173fd143a3988c921bc384459c6a858f2`

Only the core `liquidfun/Box2D/Box2D` sources are vendored, plus the upstream NOTICE. Source license notices are retained. Build-system files for other platforms are omitted. LiquidO makes the shared allocation counter in `Box2D/Common/b2Settings.cpp` atomic so independent worlds can allocate concurrently. Our bridge is in `Sources/CLiquidO/WaveBridge.cpp`.

The LiquidO package compiles this source directly, without a download at build time. Vendor C++ is compiled with `-O2` in Debug, to keep the interactive experiment responsive.

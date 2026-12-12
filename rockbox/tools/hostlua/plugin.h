/* Host shim: the real plugin.h is Rockbox's whole plugin API. The Lua core
 * only reaches it through the macros in rockconf.h, which this build points
 * at libc instead, so nothing is needed here. */

/* Host shim: stands in for Rockbox's rockconf.h so the device's integer Lua
 * core can be built as a desktop interpreter for tests. */
#ifndef _ROCKCONF_H_
#define _ROCKCONF_H_
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <setjmp.h>
#include <fcntl.h>
#include <unistd.h>
long lfloor(long x);
long lpow(long x, long y);
#define floor lfloor
#define pow lpow
#define LUAI_THROW(L,c) longjmp((c)->b, 1)
#define LUAI_TRY(L,c,a) if (setjmp((c)->b) == 0) { a }
#define luai_jmpbuf jmp_buf
#undef LUA_PATH_DEFAULT
#define LUA_PATH_DEFAULT "./?.lua"
#include <stdbool.h>
#define HZ 100
#define splashf(t, ...) fprintf(stderr, __VA_ARGS__)
#endif

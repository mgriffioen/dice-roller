/* A desktop front end for Rockbox's integer-only Lua 5.1 core: runs one
 * script with the same number semantics the iPod uses (long, truncating /
 * and C-style %). Used only by the port's test suite. */
#include <stdio.h>
#include <stdlib.h>
#include "lua.h"
#include "lauxlib.h"
#include "lualib.h"
#include "lua_user.h"

long lfloor(long x) { return x; }
long lpow(long x, long y) { long r = 1; while (y-- > 0) r *= x; return r; }
long rb_pow(long x, long n)
{
    long r = 1;
    if (n <= 0) {
        if (n == 0 || x == 1) return 1;
        if (x != -1) return x != 0 ? 1 / x : 0;
        n = -n;
    }
    while (n-- > 0) r *= x;
    return r;
}
static struct lua_OOM oom;
int set_lua_OOM(lua_State *L) { oom.L = L; oom.count++; return 0; }
struct lua_OOM *get_lua_OOM(void) { return &oom; }

/* Test output only. Deliberately not called `print`: the device has no
 * print, and app code that used one should fail here as it would there. */
static int host_print(lua_State *L)
{
    int n = lua_gettop(L), i;
    for (i = 1; i <= n; i++) {
        lua_getglobal(L, "tostring");
        lua_pushvalue(L, i);
        lua_call(L, 1, 1);
        if (i > 1) fputs("\t", stdout);
        fputs(lua_tostring(L, -1), stdout);
        lua_pop(L, 1);
    }
    fputs("\n", stdout);
    return 0;
}

static int traceback(lua_State *L)
{
    lua_getglobal(L, "debug");
    if (lua_istable(L, -1)) {
        lua_getfield(L, -1, "traceback");
        if (lua_isfunction(L, -1)) {
            lua_pushvalue(L, 1);
            lua_pushinteger(L, 2);
            lua_call(L, 2, 1);
            return 1;
        }
    }
    lua_settop(L, 1);
    return 1;
}

int main(int argc, char **argv)
{
    lua_State *L;
    int i, status;
    if (argc < 2) { fprintf(stderr, "usage: %s script.lua [args]\n", argv[0]); return 2; }
    L = luaL_newstate();
    luaL_openlibs(L);
    lua_register(L, "host_print", host_print);
    lua_newtable(L);
    for (i = 0; i < argc; i++) { lua_pushstring(L, argv[i]); lua_rawseti(L, -2, i - 1); }
    lua_setglobal(L, "arg");
    lua_pushcfunction(L, traceback);
    status = luaL_loadfile(L, argv[1]);
    if (status == 0) status = lua_pcall(L, 0, 0, 1);
    if (status != 0) { fprintf(stderr, "%s\n", lua_tostring(L, -1)); lua_close(L); return 1; }
    lua_close(L);
    return 0;
}

/* ---- Host versions of the Rockbox helpers liolib/loadlib call ---------- */
#include <stdarg.h>
#include <ctype.h>
#include <string.h>
#include <stdbool.h>
#include <limits.h>
#include <unistd.h>
#include <sys/stat.h>

void DEBUGF(const char *fmt, ...) { (void)fmt; }

int fdprintf(int fd, const char *fmt, ...)
{
    char buf[1024];
    va_list ap;
    int n;
    va_start(ap, fmt);
    n = vsnprintf(buf, sizeof buf, fmt, ap);
    va_end(ap);
    return (int)write(fd, buf, n);
}

/* Reads one line; returns bytes consumed (eol included), buffer without eol. */
int read_line(int fd, char *buffer, int buffer_size)
{
    int count = 0, num_read = 0;
    char c;
    while (count < buffer_size - 1 && read(fd, &c, 1) == 1) {
        num_read++;
        if (c == '\n') break;
        if (c == '\r') continue;
        buffer[count++] = c;
    }
    buffer[count] = 0;
    return num_read;
}

off_t ffilesize(int fd)
{
    struct stat st;
    return fstat(fd, &st) == 0 ? st.st_size : -1;
}

/* Verbatim from apps/plugins/lua/rockaux.c. */
int get_current_path(lua_State *L, int level)
{
    lua_Debug ar;
    if (lua_getstack(L, level, &ar)) {
        lua_getinfo(L, "S", &ar);
        const char *curfile = &ar.source[1];
        const char *pos = strrchr(curfile, '/');
        if (pos != NULL) {
            lua_pushlstring(L, curfile, pos - curfile + 1);
            return 1;
        }
    }
    lua_pushnil(L);
    return 1;
}

int filetol(int fd, long *num)
{
    static char buffer[LUAI_MAXNUMBER2STR];
    int retn = -1;
    char chbuf = 0;
    size_t count = 0;
    bool neg = false;
    long val;

    while (read(fd, &chbuf, 1) == 1) {
        if (retn || !isspace((unsigned char)chbuf)) {
            switch (chbuf) {
            case '-':
                if (retn > 0) goto get_digits;
                neg = true;
                continue;
            case '0':
                *num = 0;
                retn = 1;
                continue;
            default:
                goto get_digits;
            }
        }
    }
    while (read(fd, &chbuf, 1) == 1) {
get_digits:
        if (!isdigit((unsigned char)chbuf)) {
            lseek(fd, -1, SEEK_CUR);
            break;
        } else if (count < LUAI_MAXNUMBER2STR - 2)
            buffer[count++] = chbuf;
    }
    if (count) {
        buffer[count] = '\0';
        val = strtol(buffer, NULL, 10);
        *num = neg ? -val : val;
        retn = 1;
    }
    return retn;
}

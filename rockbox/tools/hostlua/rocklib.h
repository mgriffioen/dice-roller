/* Host shim: just the name liolib.c and loadlib.c expect, without the rb.*
 * library itself -- tests supply their own `rb` in Lua. */
#ifndef ROCKLIB_H
#define ROCKLIB_H
#define LUA_ROCKLIBNAME "rb"
int get_current_path(lua_State *L, int level);
int filetol(int fd, long *num);
#endif

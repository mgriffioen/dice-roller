/* Host shim: rocklibc.h maps libc names onto Rockbox's; on a desktop the
 * libc names are already the right ones. */
#include <ctype.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/types.h>
off_t ffilesize(int fd);
int read_line(int fd, char *buffer, int buffer_size);
int fdprintf(int fd, const char *fmt, ...);

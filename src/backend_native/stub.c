/*
 * Native file-system stub for the MoonBit append-only log backend.
 *
 * The MoonBit side passes file paths as UTF-8 `Bytes` and data buffers as
 * `Bytes`; lengths are read from the MoonBit object header via
 * `Moonbit_array_length`. Errors are reported as negative return values.
 */

#include <moonbit.h>

#include <stdint.h>
#include <stdio.h>
#include <string.h>
#include <stdlib.h>
#include <fcntl.h>
#include <errno.h>
#include <unistd.h>
#include <time.h>
#include <dirent.h>
#include <sys/file.h>
#include <sys/stat.h>
#include <sys/statvfs.h>
#include <sys/socket.h>
#include <netinet/in.h>
#include <poll.h>
#include <signal.h>

static volatile sig_atomic_t moonlog_shutdown_flag = 0;

static void moonlog_on_shutdown_signal(int sig) {
  (void)sig;
  moonlog_shutdown_flag = 1;
}

static char *moonlog_c_path(moonbit_bytes_t path) {
  int32_t len = Moonbit_array_length(path);
  char *p = (char *)malloc((size_t)len + 1);
  if (p == NULL) {
    return NULL;
  }
  if (len > 0) {
    memcpy(p, path, (size_t)len);
  }
  p[len] = '\0';
  return p;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_open_rw(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int fd = open(p, O_RDWR | O_CREAT, 0644);
  free(p);
  return fd;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_open_ro(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int fd = open(p, O_RDONLY);
  free(p);
  return fd;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moonlog_pread(int32_t fd, int64_t offset, int32_t len) {
  if (len < 0) {
    len = 0;
  }
  moonbit_bytes_t buf = moonbit_make_bytes_raw(len);
  if (len == 0) {
    return buf;
  }
  ssize_t n = pread(fd, buf, (size_t)len, (off_t)offset);
  if (n < 0) {
    n = 0;
  }
  if ((int32_t)n != len) {
    moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)n);
    if (n > 0) {
      memcpy(out, buf, (size_t)n);
    }
    return out;
  }
  return buf;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_pwrite(int32_t fd, int64_t offset, moonbit_bytes_t data) {
  int32_t len = Moonbit_array_length(data);
  ssize_t n = pwrite(fd, data, (size_t)len, (off_t)offset);
  return (int32_t)n;
}

/* Write the live prefix (`len` bytes) of a capacity-sized buffer. */
MOONBIT_FFI_EXPORT
int32_t moonlog_pwrite_len(int32_t fd, int64_t offset, moonbit_bytes_t data,
                           int32_t len) {
  int32_t cap = Moonbit_array_length(data);
  if (len <= 0) {
    return 0;
  }
  if (len > cap) {
    len = cap;
  }
  ssize_t n = pwrite(fd, data, (size_t)len, (off_t)offset);
  return (int32_t)n;
}

MOONBIT_FFI_EXPORT
int64_t moonlog_size(int32_t fd) {
  struct stat st;
  if (fstat(fd, &st) != 0) {
    return -1;
  }
  return (int64_t)st.st_size;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_fsync(int32_t fd) {
  return (int32_t)fsync(fd);
}

MOONBIT_FFI_EXPORT
int32_t moonlog_fdatasync(int32_t fd) {
  return (int32_t)fdatasync(fd);
}

MOONBIT_FFI_EXPORT
int32_t moonlog_close(int32_t fd) {
  return (int32_t)close(fd);
}

MOONBIT_FFI_EXPORT
int32_t moonlog_remove(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int r = remove(p);
  free(p);
  return r;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_mkdir(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int r = mkdir(p, 0755);
  free(p);
  return r;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_exists(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return 0;
  }
  int r = access(p, F_OK) == 0 ? 1 : 0;
  free(p);
  return r;
}

/*
 * Crash-recovery helpers.
 */

MOONBIT_FFI_EXPORT
int32_t moonlog_truncate(int32_t fd, int64_t size) {
  return (int32_t)ftruncate(fd, (off_t)size);
}

MOONBIT_FFI_EXPORT
int64_t moonlog_opendir(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  DIR *d = opendir(p);
  free(p);
  if (d == NULL) {
    return -1;
  }
  return (int64_t)(intptr_t)d;
}

MOONBIT_FFI_EXPORT
moonbit_bytes_t moonlog_readdir(int64_t handle) {
  DIR *d = (DIR *)handle;
  if (d == NULL) {
    return moonbit_make_bytes_raw(0);
  }
  struct dirent *ent;
  while ((ent = readdir(d)) != NULL) {
    const char *name = ent->d_name;
    if (strcmp(name, ".") == 0 || strcmp(name, "..") == 0) {
      continue;
    }
    size_t len = strlen(name);
    moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)len);
    memcpy(out, name, len);
    return out;
  }
  return moonbit_make_bytes_raw(0);
}

MOONBIT_FFI_EXPORT
int32_t moonlog_closedir(int64_t handle) {
  DIR *d = (DIR *)handle;
  if (d == NULL) {
    return 0;
  }
  return (int32_t)closedir(d);
}

/*
 * Whole-file helpers for persisted metadata (manifest / segment indexes).
 */

MOONBIT_FFI_EXPORT
moonbit_bytes_t moonlog_read_file(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return moonbit_make_bytes_raw(0);
  }
  int fd = open(p, O_RDONLY);
  free(p);
  if (fd < 0) {
    return moonbit_make_bytes_raw(0);
  }
  struct stat st;
  if (fstat(fd, &st) != 0 || st.st_size <= 0) {
    close(fd);
    return moonbit_make_bytes_raw(0);
  }
  int32_t len = (int32_t)st.st_size;
  moonbit_bytes_t buf = moonbit_make_bytes_raw(len);
  ssize_t n = read(fd, buf, (size_t)len);
  close(fd);
  if (n < 0) {
    return moonbit_make_bytes_raw(0);
  }
  if ((int32_t)n != len) {
    moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)n);
    if (n > 0) {
      memcpy(out, buf, (size_t)n);
    }
    return out;
  }
  return buf;
}

MOONBIT_FFI_EXPORT
int64_t moonlog_mtime_ns(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  struct stat st;
  if (stat(p, &st) != 0) {
    free(p);
    return -1;
  }
  free(p);
  return (int64_t)st.st_mtim.tv_sec * 1000000000 + (int64_t)st.st_mtim.tv_nsec;
}

/*
 * Identity of the file currently reachable at `path`: device and inode packed
 * into one value, or -1 when it does not exist. Ingest rotation detection
 * compares this between polls; a *different* file at the same path must be
 * read from zero even when it is already larger than the committed byte
 * position (size-only detection silently skipped the new file's head).
 */
MOONBIT_FFI_EXPORT
int64_t moonlog_file_identity(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  struct stat st;
  if (stat(p, &st) != 0) {
    free(p);
    return -1;
  }
  free(p);
  return ((int64_t)st.st_dev << 32) ^ (int64_t)st.st_ino;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_is_dir(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return 0;
  }
  struct stat st;
  int r = stat(p, &st);
  free(p);
  return (r == 0 && S_ISDIR(st.st_mode)) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_is_fifo(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return 0;
  }
  struct stat st;
  int r = stat(p, &st);
  free(p);
  return (r == 0 && S_ISFIFO(st.st_mode)) ? 1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_write_file(moonbit_bytes_t path, moonbit_bytes_t data) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int fd = open(p, O_WRONLY | O_CREAT | O_TRUNC, 0644);
  free(p);
  if (fd < 0) {
    return -1;
  }
  int32_t len = Moonbit_array_length(data);
  ssize_t n = write(fd, data, (size_t)len);
  int r = fsync(fd);
  close(fd);
  (void)r;
  if (n < 0 || (int32_t)n != len) {
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_append_file(moonbit_bytes_t path, moonbit_bytes_t data) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  // O_APPEND: the kernel positions every write atomically at the end, so
  // concurrent processes appending audit events never overwrite each other.
  int fd = open(p, O_WRONLY | O_CREAT | O_APPEND, 0644);
  free(p);
  if (fd < 0) {
    return -1;
  }
  int32_t len = Moonbit_array_length(data);
  ssize_t n = write(fd, data, (size_t)len);
  int r = fsync(fd);
  close(fd);
  (void)r;
  if (n < 0 || (int32_t)n != len) {
    return -1;
  }
  return 0;
}

MOONBIT_FFI_EXPORT
int64_t moonlog_statvfs_avail(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  struct statvfs st;
  int r = statvfs(p, &st);
  free(p);
  if (r != 0) {
    return -1;
  }
  return (int64_t)st.f_bavail * (int64_t)st.f_frsize;
}

MOONBIT_FFI_EXPORT
int64_t moonlog_statvfs_total(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  struct statvfs st;
  int r = statvfs(p, &st);
  free(p);
  if (r != 0) {
    return -1;
  }
  return (int64_t)st.f_blocks * (int64_t)st.f_frsize;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_rename(moonbit_bytes_t from, moonbit_bytes_t to) {
  char *a = moonlog_c_path(from);
  char *b = moonlog_c_path(to);
  if (a == NULL || b == NULL) {
    free(a);
    free(b);
    return -1;
  }
  int r = rename(a, b);
  free(a);
  free(b);
  return r;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_flock(int32_t fd, int32_t exclusive) {
  int op = exclusive ? LOCK_EX : LOCK_SH;
  return (int32_t)flock(fd, op | LOCK_NB);
}

MOONBIT_FFI_EXPORT
int32_t moonlog_sleep_ms(int32_t ms) {
  struct timespec ts;
  ts.tv_sec = ms / 1000;
  ts.tv_nsec = (long)(ms % 1000) * 1000000L;
  return (int32_t)nanosleep(&ts, NULL);
}

/*
 * Cold-tier support: a cold segment lives in another directory and the main
 * path becomes a symlink to it, so every existing reader keeps working.
 */

MOONBIT_FFI_EXPORT
int32_t moonlog_symlink(moonbit_bytes_t target, moonbit_bytes_t link_path) {
  char *t = moonlog_c_path(target);
  char *l = moonlog_c_path(link_path);
  if (t == NULL || l == NULL) {
    free(t);
    free(l);
    return -1;
  }
  int r = symlink(t, l);
  free(t);
  free(l);
  return r < 0 ? -1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_is_symlink(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return 0;
  }
  struct stat st;
  int r = lstat(p, &st);
  free(p);
  return (r == 0 && S_ISLNK(st.st_mode)) ? 1 : 0;
}

/*
 * Remove a path; when it is a symlink, also remove the file it points at
 * (used when a cold segment is pruned so the cold copy does not linger).
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_remove_with_link(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  char target[4096];
  target[0] = 0;
  struct stat st;
  if (lstat(p, &st) == 0 && S_ISLNK(st.st_mode)) {
    ssize_t n = readlink(p, target, sizeof(target) - 1);
    if (n > 0) {
      target[n] = 0;
    }
  }
  int r = unlink(p);
  if (target[0] != 0) {
    unlink(target);
  }
  free(p);
  return r;
}

/*
 * Run a shell command (used for webhook-style notification delivery). The
 * command string must already be shell-quoted by the caller; returns the
 * process exit status (0 on success).
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_run_command(moonbit_bytes_t cmd) {
  char *c = moonlog_c_path(cmd);
  if (c == NULL) {
    return -1;
  }
  int r = system(c);
  free(c);
  return r;
}

/*
 * Minimal TCP endpoint for the HTTP push server: listen on loopback, accept
 * one connection at a time, read/write raw bytes. All blocking.
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_tcp_listen(int32_t port) {
  int fd = socket(AF_INET, SOCK_STREAM, 0);
  if (fd < 0) {
    return -1;
  }
  int one = 1;
  setsockopt(fd, SOL_SOCKET, SO_REUSEADDR, &one, sizeof(one));
  struct sockaddr_in addr;
  memset(&addr, 0, sizeof(addr));
  addr.sin_family = AF_INET;
  addr.sin_addr.s_addr = htonl(INADDR_LOOPBACK);
  addr.sin_port = htons((uint16_t)port);
  if (bind(fd, (struct sockaddr *)&addr, sizeof(addr)) != 0) {
    close(fd);
    return -2;
  }
  if (listen(fd, 16) != 0) {
    close(fd);
    return -3;
  }
  return fd;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_tcp_accept(int32_t listen_fd) {
  int fd = accept(listen_fd, NULL, NULL);
  return fd < 0 ? -1 : fd;
}

/* Read up to `max` bytes; an empty result means EOF or error. */
MOONBIT_FFI_EXPORT
moonbit_bytes_t moonlog_conn_read(int32_t fd, int32_t max) {
  if (max <= 0) {
    max = 4096;
  }
  moonbit_bytes_t buf = moonbit_make_bytes_raw(max);
  ssize_t n = read(fd, buf, (size_t)max);
  if (n <= 0) {
    return moonbit_make_bytes_raw(0);
  }
  if ((int32_t)n != max) {
    moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)n);
    memcpy(out, buf, (size_t)n);
    return out;
  }
  return buf;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_conn_write(int32_t fd, moonbit_bytes_t data) {
  int32_t len = Moonbit_array_length(data);
  int32_t off = 0;
  /* Loop until the whole buffer is written: a single write() may be short
     when the peer's receive window is small or the socket buffer is full. */
  while (off < len) {
    /* MSG_NOSIGNAL: a client that vanished mid-request must not kill the
       server with SIGPIPE when the error response is written; send() then
       reports EPIPE instead. */
    ssize_t n = send(fd, data + off, (size_t)(len - off), MSG_NOSIGNAL);
    if (n < 0) {
      if (errno == EINTR) {
        continue;
      }
      return off > 0 ? off : -1;
    }
    off += (int32_t)n;
  }
  return off;
}

/*
 * Bound how long a slow or stalled client can hold the (serial) HTTP server:
 * reads fail with EAGAIN after `recv_ms` and writes after `send_ms`, so a
 * partial request can no longer wedge the accept loop and starve the queue
 * drain. Zero disables the corresponding timeout.
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_conn_set_timeouts(int32_t fd, int32_t recv_ms, int32_t send_ms) {
  if (recv_ms > 0) {
    struct timeval tv;
    tv.tv_sec = recv_ms / 1000;
    tv.tv_usec = (recv_ms % 1000) * 1000;
    setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &tv, sizeof(tv));
  }
  if (send_ms > 0) {
    struct timeval tv;
    tv.tv_sec = send_ms / 1000;
    tv.tv_usec = (send_ms % 1000) * 1000;
    setsockopt(fd, SOL_SOCKET, SO_SNDTIMEO, &tv, sizeof(tv));
  }
  return 0;
}

/*
 * Half-close the write side before closing. Closing a socket that still has
 * unread input may send RST instead of FIN, which can truncate the response
 * the client was about to read; shutdown(SHUT_WR) flushes it first.
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_conn_close_graceful(int32_t fd) {
  shutdown(fd, SHUT_WR);
  return close(fd);
}

/*
 * FIFO support (lightweight message-queue subscription): create a named pipe,
 * open it for reading (blocks until a writer appears), and read chunks until
 * the writer closes.
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_mkfifo(moonbit_bytes_t path, int32_t mode) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int r = mkfifo(p, (mode_t)mode);
  free(p);
  return r < 0 ? -1 : 0;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_open_read_blocking(moonbit_bytes_t path) {
  char *p = moonlog_c_path(path);
  if (p == NULL) {
    return -1;
  }
  int fd = open(p, O_RDONLY);
  free(p);
  return fd;
}

/* Read one chunk from a blocking descriptor; empty means EOF. */
MOONBIT_FFI_EXPORT
moonbit_bytes_t moonlog_read_blocking(int32_t fd, int32_t max) {
  if (max <= 0) {
    max = 4096;
  }
  moonbit_bytes_t buf = moonbit_make_bytes_raw(max);
  ssize_t n = read(fd, buf, (size_t)max);
  if (n <= 0) {
    return moonbit_make_bytes_raw(0);
  }
  if ((int32_t)n != max) {
    moonbit_bytes_t out = moonbit_make_bytes_raw((int32_t)n);
    memcpy(out, buf, (size_t)n);
    return out;
  }
  return buf;
}

/*
 * Accept with a timeout: wait up to `ms` milliseconds for a pending
 * connection. Returns the connection fd, or -1 on timeout/error. Lets the
 * HTTP server keep draining its backlog while no client is connecting.
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_tcp_accept_timeout(int32_t listen_fd, int32_t ms) {
  struct pollfd pfd;
  pfd.fd = listen_fd;
  pfd.events = POLLIN;
  pfd.revents = 0;
  int r = poll(&pfd, 1, ms);
  if (r <= 0) {
    return -1;
  }
  int fd = accept(listen_fd, NULL, NULL);
  return fd < 0 ? -1 : fd;
}

/*
 * Graceful-shutdown support: install handlers for SIGTERM/SIGINT that only set
 * a flag, and let the MoonBit loop poll it. The HTTP server uses this to drain
 * its in-memory backlog before exiting, so buffered requests are never lost.
 */
MOONBIT_FFI_EXPORT
int32_t moonlog_install_shutdown_handler(void) {
  struct sigaction sa;
  memset(&sa, 0, sizeof(sa));
  sa.sa_handler = moonlog_on_shutdown_signal;
  sigaction(SIGTERM, &sa, NULL);
  sigaction(SIGINT, &sa, NULL);
  return 0;
}

MOONBIT_FFI_EXPORT
int32_t moonlog_shutdown_requested(void) {
  return moonlog_shutdown_flag ? 1 : 0;
}
MOONBIT_FFI_EXPORT
int32_t moonlog_fflush_stdout(void) {
  return fflush(stdout);
}

MOONBIT_FFI_EXPORT
void moonlog_exit_process(int32_t code) {
  fflush(stdout);
  fflush(stderr);
  exit(code);
}

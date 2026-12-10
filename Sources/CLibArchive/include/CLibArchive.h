#ifndef SPIGOT_CLIBARCHIVE_H
#define SPIGOT_CLIBARCHIVE_H

#include <stddef.h>
#include <stdint.h>
#include <sys/stat.h>
#include <sys/types.h>

#ifdef __cplusplus
extern "C" {
#endif

typedef struct archive archive_t;
typedef struct archive_entry archive_entry_t;

/* Return codes used by libarchive. Only the values SpigotKit branches on. */
enum spigot_archive_result {
    SPIGOT_ARCHIVE_OK = 0,
    SPIGOT_ARCHIVE_EOF = 1,
    SPIGOT_ARCHIVE_RETRY = -10,
    SPIGOT_ARCHIVE_WARN = -20,
    SPIGOT_ARCHIVE_FAILED = -25,
    SPIGOT_ARCHIVE_FATAL = -30
};

archive_t *archive_read_new(void);
int archive_read_support_filter_all(archive_t *a);
int archive_read_support_format_all(archive_t *a);
int archive_read_open_filename(archive_t *a, const char *filename, size_t block_size);
int archive_read_next_header(archive_t *a, archive_entry_t **entry);
int archive_read_data_block(archive_t *a, const void **buffer, size_t *size, int64_t *offset);
int archive_read_data_skip(archive_t *a);
int archive_read_close(archive_t *a);
int archive_read_finish(archive_t *a);
int archive_read_free(archive_t *a);

const char *archive_error_string(archive_t *a);
int archive_errno(archive_t *a);

const char *archive_entry_pathname_utf8(const archive_entry_t *entry);
const char *archive_entry_symlink_utf8(const archive_entry_t *entry);
const char *archive_entry_hardlink_utf8(const archive_entry_t *entry);
mode_t archive_entry_mode(const archive_entry_t *entry);
int64_t archive_entry_size(const archive_entry_t *entry);
mode_t archive_entry_perm(const archive_entry_t *entry);
int archive_entry_is_encrypted(const archive_entry_t *entry);

#ifdef __cplusplus
}
#endif

#endif

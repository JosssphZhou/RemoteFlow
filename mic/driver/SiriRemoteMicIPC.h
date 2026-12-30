#ifndef SIRI_REMOTE_MIC_IPC_H
#define SIRI_REMOTE_MIC_IPC_H

#include <errno.h>
#include <fcntl.h>
#include <grp.h>
#include <stdio.h>
#include <stdlib.h>
#include <sys/mman.h>
#include <sys/stat.h>
#include <unistd.h>

#include "SiriRemoteMicShared.h"

#define SRM_RING_MODE 0640

static inline int srm_ring_identity(const struct stat *st, uid_t owner, gid_t group, mode_t mode)
{
    return st->st_uid == owner && st->st_gid == group && (st->st_mode & 07777) == mode;
}

// Validate the actual descriptor before resizing or mapping. Never unlink an
// unexpected object: another process could already have that object mapped.
static inline int srm_open_writer_ring(void)
{
#ifdef SRM_OFFLINE_TEST
    char name[32];
    const char *suffix = getenv("SRM_IPC_SUFFIX");
    if (!suffix || suffix[0] != '.' || !suffix[1] ||
        snprintf(name, sizeof(name), "%s%s", SRM_SHM_NAME, suffix) >= (int)sizeof(name))
    {
        errno = EINVAL;
        return -1;
    }
    const uid_t owner = geteuid();
    const gid_t group = getegid();
    const mode_t mode = 0600;
#else
    if (geteuid() != 0) { errno = EPERM; return -1; }
    const struct group *audio = getgrnam("_coreaudiod");
    if (audio == NULL || audio->gr_gid == 0) { errno = ENOENT; return -1; }
    const char *name = SRM_SHM_NAME;
    const uid_t owner = 0;
    const gid_t group = audio->gr_gid;
    const mode_t mode = SRM_RING_MODE;
#endif

    int fd = shm_open(name, O_RDWR, 0);
    if (fd < 0 && errno == ENOENT)
    {
        // Darwin does not implement fchown/fchmod for POSIX shared memory.
        // Set ownership at creation, before starting capture workers.
        const gid_t previousGroup = getegid();
        if (group != previousGroup && setegid(group) < 0) { return -1; }
        const mode_t previousMask = umask(0027);
        fd = shm_open(name, O_CREAT | O_EXCL | O_RDWR, mode);
        const int savedError = errno;
        umask(previousMask);
        if (group != previousGroup && setegid(previousGroup) < 0)
        {
            if (fd >= 0) { close(fd); }
            return -1;
        }
        if (fd < 0) { errno = savedError; return -1; }
    }
    if (fd < 0) { return -1; }

    struct stat st;
    if (fstat(fd, &st) < 0) { goto fail; }
    if (!srm_ring_identity(&st, owner, group, mode)) { errno = EACCES; goto fail; }
    if (st.st_size == 0)
    {
        if (ftruncate(fd, sizeof(SRMSharedMemory)) < 0) { goto fail; }
    }
    else if (st.st_size < (off_t)sizeof(SRMSharedMemory))
    {
        errno = EINVAL;
        goto fail;
    }
    return fd;

fail:
    {
        const int error = errno;
        close(fd);
        errno = error;
        return -1;
    }
}

// StartIO maps the ring before it asks the supervisor to launch the router.
static inline int srm_prepare_ring(void)
{
    const int fd = srm_open_writer_ring();
    return fd < 0 ? -1 : close(fd);
}

#endif

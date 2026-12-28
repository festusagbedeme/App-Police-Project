//
//  ap_process.c
//  AppPolice — lightweight libproc helpers used by the modern UI.
//

#include "ap_process.h"

#include <errno.h>
#include <libproc.h>
#include <pwd.h>
#include <string.h>
#include <sys/proc_info.h>

int ap_list_pids(pid_t *buffer, int maxcount) {
	if (!buffer || maxcount <= 0)
		return proc_listpids(PROC_ALL_PIDS, 0, NULL, 0);
	return proc_listpids(PROC_ALL_PIDS, 0, buffer, maxcount * (int)sizeof(pid_t));
}

int ap_proc_cputime(pid_t pid, uint64_t *cputime) {
	struct proc_taskinfo info;
	int n;

	if (!cputime)
		return EINVAL;

	errno = 0;
	n = proc_pidinfo(pid, PROC_PIDTASKINFO, 0, &info, PROC_PIDTASKINFO_SIZE);
	if (n <= 0)
		return errno ? errno : EIO;

	*cputime = info.pti_total_user + info.pti_total_system;
	return 0;
}

int ap_proc_identity(pid_t pid, uid_t *uid, uint64_t *start_time) {
	struct proc_bsdinfo info;
	int n;

	errno = 0;
	n = proc_pidinfo(pid, PROC_PIDTBSDINFO, 0, &info, PROC_PIDTBSDINFO_SIZE);
	if (n <= 0)
		return errno ? errno : EIO;

	if (uid)
		*uid = info.pbi_uid;
	if (start_time)
		*start_time = info.pbi_start_tvsec;
	return 0;
}

int ap_proc_name(pid_t pid, char *buffer, int buffer_len) {
	char path[PROC_PIDPATHINFO_MAXSIZE];
	const char *base;
	size_t len;
	int n;

	if (!buffer || buffer_len <= 1)
		return 0;
	buffer[0] = '\0';

	n = proc_pidpath(pid, path, sizeof(path));
	if (n > 0) {
		base = strrchr(path, '/');
		base = base ? base + 1 : path;
		len = strlen(base);
		if (len > 0) {
			if (len >= (size_t)buffer_len)
				len = (size_t)buffer_len - 1;
			memcpy(buffer, base, len);
			buffer[len] = '\0';
			return (int)len;
		}
	}

	// Fall back to the (possibly truncated) BSD process name.
	n = proc_name(pid, buffer, buffer_len);
	if (n <= 0) {
		buffer[0] = '\0';
		return 0;
	}
	buffer[buffer_len - 1] = '\0';
	return (int)strlen(buffer);
}

int ap_username_for_uid(uid_t uid, char *buffer, int buffer_len) {
	struct passwd pwd;
	struct passwd *result = NULL;
	char scratch[4096];

	if (!buffer || buffer_len <= 0)
		return 0;
	buffer[0] = '\0';

	if (getpwuid_r(uid, &pwd, scratch, sizeof(scratch), &result) == 0 && result && result->pw_name) {
		strncpy(buffer, result->pw_name, (size_t)buffer_len - 1);
		buffer[buffer_len - 1] = '\0';
		return 1;
	}
	return 0;
}

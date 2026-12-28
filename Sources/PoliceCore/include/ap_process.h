//
//  ap_process.h
//  AppPolice — lightweight libproc helpers used by the modern UI.
//

#ifndef AP_PROCESS_H
#define AP_PROCESS_H

#include <sys/types.h>
#include <stdint.h>

// Enumerate all PIDs on the system.
// Returns the number of bytes written/required (same convention as proc_listpids).
// Pass NULL / 0 to query the required buffer size.
int ap_list_pids(pid_t *buffer, int maxcount);

// Fetch total CPU time (user + system, nanoseconds) for a process.
// Returns 0 on success, or an errno value on failure.
int ap_proc_cputime(pid_t pid, uint64_t *cputime);

// Fetch the owning uid and start time (seconds since epoch) of a process.
// Returns 0 on success, or an errno value on failure.
int ap_proc_identity(pid_t pid, uid_t *uid, uint64_t *start_time);

// Get the display name (basename of the executable path, falling back to the
// BSD process name) for a process. Returns the name length, or 0 on failure.
int ap_proc_name(pid_t pid, char *buffer, int buffer_len);

// Resolve a uid to a user name. Thread-safe. Returns 1 on success.
int ap_username_for_uid(uid_t uid, char *buffer, int buffer_len);

#endif /* AP_PROCESS_H */

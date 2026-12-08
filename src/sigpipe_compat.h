#pragma once

/*
 * Ignore SIGPIPE so that writing to a child whose stdin has gone away
 * yields EPIPE instead of killing the process. Kept in C because Vala's
 * Posix.signal()/sigaction bindings emit a `sighandler_t` temporary, a
 * glibc-only typedef (macOS/BSD spell it `sig_t`).
 */
void parla_ignore_sigpipe (void);

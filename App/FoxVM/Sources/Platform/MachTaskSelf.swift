// SPDX-License-Identifier: GPL-2.0-or-later

@preconcurrency import Darwin

/// Isolates Darwin's `mach_task_self_` global port behind `@preconcurrency import`
/// so Swift 6 strict concurrency accepts task port queries.
enum ProcessTaskPort {
    static var current: mach_port_t {
        mach_task_self_
    }
}

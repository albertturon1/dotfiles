---
name: long-run
description: Keep the local Mac awake for active work that needs it, and handle explicitly requested sleep or notifications when that work ends.
---

# Long run

Use this skill when asked to keep the Mac awake, or when an active, authorized task needs this Mac to stay awake to continue unattended. For example, an active local benchmark or browser run may need the assertion. A remote check or a task waiting for user input does not require the Mac to stay awake. The task's own workflow handles verification, retries, and reporting blockers.

Reassess during the task: before starting a longer local operation, after a failure or retry changes the plan, and when switching between local execution and waiting. Determine from the current work whether idle sleep would interrupt it. Start the assertion when it would, even if the task looked short at first. Release it during waits that require no local execution. Reassess when local work resumes.

1. Keep at most one `caffeinate -i -t <seconds>` assertion for this run. Set a hard deadline when starting the first assertion (default eight hours), and use the time remaining to that deadline if restarting after a pause. Save the active PID in a run-specific file. Confirm identity with `ps -p <pid> -o command=` and confirm the assertion with `pmset -g assertions`. If it fails or reaches the hard cap, report that. Extend the deadline only for a new authorized run or a user-requested extension.
2. Keep the assertion while the local work needs it. On completion, failure, cancellation, or a pause that no longer needs local execution, verify the recorded process identity, release only this run's assertion, and verify its release. If the process already exited, the assertion has expired.
3. Send a system notification or put the Mac to sleep only when requested. If both were requested, send the result before sleeping. An idle sleep assertion does not guarantee wakefulness with the lid closed.

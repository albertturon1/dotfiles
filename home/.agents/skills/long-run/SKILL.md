---
name: long-run
description: Keep a Mac awake during unattended work and manage sleep or notification when the run ends. Use when the user asks to keep the machine awake, leaves a task running unattended, or asks for sleep or a notification at the end.
---

# Long run

1. Define completion as an observable result. Start one `caffeinate -i -t <seconds>` for this run with a hard cap (default eight hours) and save its PID in a run-specific file. Confirm with `ps -p <pid> -o command=` and `pmset -g assertions`. If the assertion fails to start or expires while work is still active, report that and continue tracking the work.
2. Track the work and its dependent commands and delegates. Retry recoverable failures within the task's constraints. A required task with unknown status or an outcome still waiting for verification is still in progress.
3. Apply the outcome below. Only manage the `caffeinate` instance started for this run. Verify its saved process identity before stopping it. If it already exited, the assertion has expired.

| Outcome | Action |
| --- | --- |
| In progress | Keep the assertion active within its cap and keep tracking the work. |
| Succeeded | Confirm the completion condition and all tracked work has ended. Release this run's assertion and verify the release with `pmset -g assertions`. Send the result notification before sleeping the Mac if the user requested sleep for this run. |
| Failed or blocked | Report the blocker. Leave this run's existing assertion to expire at its original cap. |
| Cancelled | Release this run's assertion when its work has stopped. |

Send a macOS notification with `osascript` for each terminal outcome and report it in the conversation. An idle sleep assertion does not guarantee wakefulness with the lid closed.

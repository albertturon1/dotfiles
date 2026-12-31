# Dispatch by harness

- **Native Codex:** Use `spawn_agent` with `fork_turns: "none"` for a fresh context. Send a self-contained brief.
- **T3 Code:** A new `delegate_task` receives the brief without parent history. Call `orchestrator_capabilities` before the first `delegate_task` in the thread. Apply the thread's provider and model instructions.
- **Other harnesses:** Use the available delegation mechanism. When supported, configure review and verification sessions with read-only access. Report any access or isolation gap that affects the task.

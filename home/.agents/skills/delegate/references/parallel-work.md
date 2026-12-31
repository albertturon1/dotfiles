# Multi-agent implementation

- Record deliverables, dependencies, and the final combined check. Dispatch work when its prerequisites are ready. Keep interdependent work with one owner while the interface is still open.

- Give each independently deliverable part one owner, an edit scope, a common base, and the agreed interface, including error semantics where relevant. Assign shared files and integration to the lead.
- Give concurrent writers separate Git worktrees and independent mutable test resources. Transfer relevant uncommitted inputs as an exact patch and any new files. Have each worker establish and record that baseline before task edits. Compare results against that baseline so transferred inputs are attributed to the starting state. If isolation or the intended baseline is unavailable, sequence the writers.
- Assemble the changes in the authorized working checkout before presenting the result. Check the combined behavior across interfaces with the repo's normal entry points. Report uncovered behavior and give the user the candidate that was actually checked.

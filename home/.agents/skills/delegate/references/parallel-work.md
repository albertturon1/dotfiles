# Parallel implementation

- Give each independently deliverable part one owner, an edit scope, a common base, and the agreed interface, including error semantics where relevant. Assign shared files and integration to the coordinator. Keep interdependent work with one owner when the interface is still open.
- Give concurrent writers separate Git worktrees and independent mutable test resources. Transfer relevant uncommitted inputs as an exact patch and any new files. Have each worker establish and record that baseline before task edits. Compare results against that baseline so transferred inputs are attributed to the starting state. If isolation or the intended baseline is unavailable, sequence the writers.
- Assemble the changes in the intended checkout under the user's Git permissions. Check the combined behavior across the interface where parts interact and report any behavior you could not verify.

---
name: verify-download-organizer-lifecycle
description: "Model-check Slicer Router's Download Organizer opt-in, folder picker, watcher ownership, startup baseline, duplicate notifications, and stale move authorization. Use when changing Organizer settings, app startup, or watcher and move-worker coordination."
---

# Verify the Download Organizer lifecycle

From the Slicer Router root, run the bounded TLA+ check with Python 3 and Java 11 or newer.

```sh
python3 scripts/check-organizer-model.py lifecycle
```

The runner checks [the lifecycle model](Lifecycle.tla) with [the intended configuration](Good.cfg), then checks each `Mutant*.cfg` for its named invariant violation. Use `--traces` for the full counterexamples. Use pstack's `/statechart` skill to read a counterexample or draw a statechart. Run the companion `verify-download-organizer-moves` skill when a change also affects the filesystem move protocol.

## Read the results

| Invariant | Organizer behavior | Broken behavior exercised by TLC |
| --- | --- | --- |
| `PersistedOptIn` | Setup starts at `NeverAsked`. Explicit confirmation writes `Enabled(destination)`. Skip and Disable write `Off` with no destination. Cancel preserves the previous persisted choice. Restart reads that choice. | Enable on first launch, picker cancellation, or Skip. Forget to write `Off` on Skip. Enable on restart despite `Off`. |
| `NoSetupAfterDecision` | A foreground launch can offer first-run setup while the choice is `NeverAsked`. | Prompt on launch after the operator skips setup. |
| `WatchersAuthorized` and `SingleWatcherOwner` | The running app can grant one watcher ownership while the Organizer is on. | Start a watcher before opt-in or let a second contender claim ownership. |
| `NewDownloadsOnly` | A watcher snapshots the files present at start. It accepts arrivals during its own session. | Skip the snapshot and enqueue a pre-existing file. |
| `SinglePendingMove` | Repeated notifications can queue only one move at a time per file identity. The successful move removes the source from Downloads. | Deliver a duplicate notification while the first request is pending and enqueue it again. |
| `MovesRequireCurrentAuthorization` | A move commits only while its watcher session and selected destination are current. A queued source stays in Downloads if the app disables or changes the destination before commit. The new watcher includes that source in its baseline. | Finish pending work after Disable, after restarting at the same destination, or after switching destinations. |

If TLC reports a new violation, use the action sequence to identify the first unexpected settings write, watcher start, or move commit. Replay that sequence through the corresponding application entry point when it exists. To check a deliberate behavior change, update the invariant and the matching negative control, then run the suite again.

## Keep the check aligned with the code

The base revision for this check is `924577ecbc4955fbd9083dcfb2792e3393827cef`. The model specifies the proposed desktop Organizer lifecycle. Its persisted states match `OrganizerPreference`. [Organizer types](../../../crates/slicer-router-core/src/organizer.rs)

- Check that `Config::load`, `Config::set_organizer`, and `Config::save` preserve `NeverAsked`, `Off`, and `Enabled(destination)` across restart. Check that a failed write leaves the previous choice in force. [Settings persistence](../../../crates/slicer-router-core/src/config.rs)
- Check that the desktop instance which owns the Organizer starts at most one watcher. Check that the settings commands and the move worker synchronize ownership, baseline capture, and move authorization as the model assumes. [Desktop entry points](../../../app/src-tauri/src/main.rs)

The lifecycle and move models run separately. For a cross-volume move, coordinate the final authorization check with publication so Disable or a destination change cannot slip between them. Specify how to finish or abandon cleanup for an already published copy. Test those interleavings against the integrated adapter. Also exercise concurrent routing and organizer settings edits so a stale save cannot restore an earlier opt-in.

Update the source revision after comparing the implementation with each modeled action, including which steps the implementation makes indivisible.

## Check the bounds and assumptions

TLC explores two watcher contenders, two destinations, up to three watcher starts, one file already in Downloads, and two potential new file identities. It can deliver a notification repeatedly and retain pending work across settings changes or restart. Each file identity arrives once. The model allows a pending request to become stale and then checks its authorization at commit.

The model treats each committed settings write, each watcher start with its baseline snapshot, and each authorized move commit as an indivisible step. Crash recovery, failed settings writes, filesystem behavior, file-open routing, notification loss, OS permissions, and UI timing are outside the model. The invariants check safety within the stated bounds. They allow a download to stay in Downloads indefinitely.

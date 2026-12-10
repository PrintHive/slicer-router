---
name: verify-download-organizer-moves
description: Model-check Download Organizer file moves in Slicer Router. Use when changing destination collisions, atomic rename, staged copy verification, source identity, deletion, or crash recovery.
---

# Verify Download Organizer moves

From the repository root, run the good model and its negative controls with Python 3 and Java 11 or newer.

```sh
python3 scripts/check-organizer-model.py moves
```

The runner checks the SHA-256 digest of the pinned TLA+ tools 1.7.4 jar. Set `TLA2TOOLS_JAR` to use a local copy and `JAVA` to select a Java binary. Add `--traces` to print the shortest counterexample for each mutant. Use `/statechart` to read or visualize traces when reviewing the protocol.

## Check the move and its outcomes

[Moves.tla](Moves.tla) models both transfer paths. `RenameOriginal` atomically moves the observed source to a vacant name on the same volume. The cross-volume path stages a private copy, verifies it, and publishes it without replacing an existing destination. Only then can it delete the source. After publication, the organizer can restart before it records the result in memory. `RecognizePublication` recovers the verified destination for the same operation so that a retry can skip copying and resolve source cleanup.

| Invariant | Rule checked | Negative control |
| --- | --- | --- |
| `ExistingDestinationsUnchanged` | Both transfer paths preserve a destination that another writer creates, even after the organizer selects that name. | Let either transfer replace a late arrival. |
| `OnlyVerifiedCopiesPublished` | A cross-volume copy becomes visible at its final path after verification. | Publish a copied file before verification. |
| `OriginalPreserved` | Before the organizer removes the original, a verified destination exists or the same atomic rename creates it. | Delete the original while its only surviving copy is still staged. |
| `ReplacementPreserved` | The organizer leaves a new file at the source path untouched, including when the owner replaces the source after publication. | Delete by path after publication and erase the replacement. |
| `AtMostOnePublication` | A restart or retry reuses the result of the same move. | Forget publication after a crash and publish the same file at the second name. |
| `BothPresentHasBothFiles` | `BothPresent` records a verified destination and a present source path. | Return `BothPresent` after a successful source removal. |
| `SourceRetainedHasOnlySource` | `SourceRetained` records a present source path and no published destination for this move. | Return `SourceRetained` after publishing and failing to delete. |
| `MovedHasDestinationAndNoSource` | `Moved` records a verified destination and an empty source path. | Return `Moved` after deletion fails. |

If another writer replaces the source before publication, the organizer can discard the stage and report `SourceRetained`. If it already read the original through the original file handle, it can publish the copy after verification and report `BothPresent`. Both outcomes preserve the replacement and give a reason that identifies the changed source. The reports describe the paths at the time of observation.

## Match the model to the filesystem code

The model covers the `DownloadCandidate`, `ObservedFileIdentity`, and `MoveOutcome` contract in [organizer.rs](../../../crates/slicer-router-core/src/organizer.rs). The contract sync commit is `924577ecbc4955fbd9083dcfb2792e3393827cef`. Record a new sync commit after comparing the model with the filesystem implementation and replaying the counterexamples.

TLC exhausts the schedules of one logical move, one source path, two ordered candidate names, one external replacement, and one stage at a time. A competing writer can claim either destination at any point before publication. The model can repeat crashes and retries. Occupied destinations stay in place. The original's identity and contents stay fixed once opened. The model checks safety without assuming that a retry eventually succeeds.

When implementing or changing the filesystem adapter, map each model action to the real calls and check these assumptions on the supported filesystems.

- Race a writer into the chosen name between lookup and publication. Verify that the same-volume rename and cross-volume publish both refuse to replace it. Include an already occupied base name, a collision on the next candidate, and case-equivalent or aliased paths the platform can resolve to the same file.
- Verify that same-volume rename acts on the observed source, that staged copies use an exclusive private path, and that verification covers the bytes read from the original identity. Exercise short writes, corruption, and termination before verification and before publication.
- Establish how the published file remains associated with the same operation across a process crash. Kill the process immediately after publication and around each journal update and source deletion. Restart and check that the organizer recovers the exact destination, reuses it after `BothPresent`, and leaves one published copy. Check flush and directory durability separately if the adapter promises recovery after power loss.
- Race source replacement between identity validation and rename or unlink. Establish that the filesystem operation or coordination makes the identity check and removal indivisible with respect to source replacement. Verify that the replacement survives and that the adapter reports the actual paths and reason on deletion failure.
- Check how the adapter prevents simultaneous workers for the same operation from publishing independently. Check how it detects or excludes external changes to a verified destination before source deletion, and how restart handles leftover private staging files.

Update `Good.cfg` and the relevant mutant when the contract changes. Run the model suite again, then use the reported counterexample steps as filesystem regression scenarios once the adapter exists.

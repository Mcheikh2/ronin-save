class_name RSaveFaults
extends RefCounted
## Fault injection for tests of [RSaveAtomicWriter]. Production code leaves [member RSaveStore.faults]
## null, and the writer then skips every hook.
##
## A "crash" stops the write right after the named stage and leaves the files exactly as they are, as
## if the game had been killed at that moment. The test then reads the folder with a fresh store, as a
## restarted game would.

## Stage after which the write stops (see [constant RSaveAtomicWriter.STAGES]); "" for none.
var crash_after: String = ""
## When 0 or more: only this many bytes reach the temporary file, which is then closed, and the write
## stops (a crash in the middle of writing).
var torn_write_bytes: int = -1
## Pretend the flush failed (a full disk).
var fail_flush: bool = false
## Flip a bit in the bytes read back from the temporary file (a disk returning other data).
var corrupt_read_back: bool = false
## Pretend the final rename failed (another program holding the file).
var fail_commit_rename: bool = false
## Stages the last write reached, in order.
var stages: Array[String] = []


func reached(stage: String) -> bool:
	stages.append(stage)
	return stage == crash_after

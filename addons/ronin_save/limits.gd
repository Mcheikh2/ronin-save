class_name RSaveLimits
extends RefCounted
## Size and depth limits. They bound the memory and time a damaged or hostile file can cost: the
## payload of a file larger than [member max_file_bytes] is never read (only its header, metadata and
## thumbnail, each within its own limit), a payload that claims to decompress past
## [member max_payload_bytes] is refused before decompression, and the decoder stops at
## [member max_depth] and [member max_values]. Saving applies the same limits, so a game can never
## write a save that a load with the same limits would refuse.
##
## Lowering a limit in a game update: saves already on disk that exceed the new limit are not treated
## as damaged. A load gives [constant RSaveError.Code.OVER_LIMITS] and moves nothing, the slot lists as
## [constant RSaveSlotInfo.Status.OVER_LIMITS], and [method RSaveStore.load_slot] can load such a save
## with the earlier limits passed for that call. Keep the earlier limits in the game for that purpose.
##
## The defaults leave room for large saves: of the game-shaped payloads measured for this library, the
## largest is 3.9 MiB in the binary form and the one with the most values counts 59,507
## (docs/BENCHMARKS.md; [method RSaveCodec.value_count] gives the count of your own data). The worst
## crafted file built for SECURITY.md made one load peak at about 256 MB of memory; lower the limits for
## tighter bounds.

## Largest file read or written, in bytes.
var max_file_bytes: int = 64 * 1024 * 1024
## Largest payload after decompression, in bytes.
var max_payload_bytes: int = 32 * 1024 * 1024
## Largest metadata section, in bytes (title, times, versions, the game's own summary).
var max_meta_bytes: int = 64 * 1024
## Largest thumbnail, in bytes of PNG.
var max_thumbnail_bytes: int = 2 * 1024 * 1024
## Deepest nesting of arrays and dictionaries.
var max_depth: int = 64
## Most values one save or load may hold: each scalar, each Array element, each Dictionary key and
## value, and each string of a PackedStringArray. Other packed arrays count as one value.
var max_values: int = 1_000_000

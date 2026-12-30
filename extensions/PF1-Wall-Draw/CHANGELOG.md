# Wall Draw changelog

## 1.9.0

- Players can draw walls from their own Cast actions. The host validates and creates each wall, with optional GM approval disabled by default.

## 1.8.10

- Deleting a linked marker or Combat Tracker entry removes its managed wall. Prevent wound resets from restoring panels during deletion. Retain 1.8.7 LoS handling.

## 1.8.7

- Handle module-qualified map paths, retry exports using a live record and check native barriers on a temporary copy if direct module export fails.
- Accept successful paint strokes that return true. Show the export failure even if the guide fails and report details in the host console.

## 1.8.6

- Place the matching Wall Art barrier along each intact straight section and verify the exported geometry and blocking mode before accepting it.
- Allow a verified single-layer update without Wall Art. Use database paths for export and import and accept UTF-8 byte order marks and platform line endings.
- Explain automatic LoS failures in the wall manager and track failed layer deletions for retry.

## 1.8.5

Imported the existing package into the source repository with its original version and contents.

# Wall Draw changelog

## 1.8.9

- Try to refresh live sight and movement after wall removal, a full breach or switching LoS off. Use an existing PF1 Wall Art image without barriers and check that the temporary layer is removed. Needs live testing in Fantasy Grounds 5.1.18.

## 1.8.8

- Remove old LoS layers before placing replacements on breach, restore or redraw. Check for leftover layer IDs when a live snapshot is available and keep failed IDs for retry.
- Clean up the wall when its linked marker or Combat Tracker proxy is deleted. Ignore wound resets during removal.
- Notify optional map geometry listeners once after a batch of LoS edits.

## 1.8.7

- Handle module-qualified map paths, retry exports using a live record and check native barriers on a temporary copy if direct module export fails.
- Accept successful paint strokes that return true. Show the export failure even if the guide fails and report details in the host console.

## 1.8.6

- Place the matching Wall Art barrier along each intact straight section and verify the exported geometry and blocking mode before accepting it.
- Allow a verified single-layer update without Wall Art. Use database paths for export and import and accept UTF-8 byte order marks and platform line endings.
- Explain automatic LoS failures in the wall manager and track failed layer deletions for retry.

## 1.8.5

Imported the existing package into the source repository with its original version and contents.

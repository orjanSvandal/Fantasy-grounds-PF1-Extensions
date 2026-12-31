# Geo 0.12.4 bounds diagnostic

Test only. Keep the installed Geo 0.12.4 enabled. Save the single raw file [extension.xml](Geo-Bounds-Probe/extension.xml) in a new folder named `Geo-Bounds-Probe` under the Fantasy Grounds data folder's `extensions` directory. Make sure the file is named `extension.xml` without a .txt suffix. Enable **Geo Bounds Probe** alongside Geo when loading the campaign. Remove the diagnostic folder after use with Fantasy Grounds closed.

Open one affected map as GM. Leave the original layer names and transforms in place. Run `/mgboundsprobe`. If both maps are open, use the exact IDs instead.

```
/mgboundsprobe image.id-00001.image
/mgboundsprobe image.id-00015.image@FG Battle Maps
```

Look in the campaign folder for the two filenames reported in local GM chat. Check the layer names before sharing the two small text files privately. No need to send the database, module, images, tokens or wall coordinates. A screenshot of the Layers panel with the ground layer indicated is useful when several images are present.

The command observes one synchronous Geo capture per invocation, including its usual private module copy and temporary export cleanup. It restores the parser immediately, including on error. No polling or automatic captures. It reports native image and asset dimensions where available, native layer ID lookups by name, exported layer fields and parent links, transform values, candidate rankings, grid offset, resulting bounds and fallback reasons. Unresolved parents remain unresolved. The report does not assume they are implicit roots. Layer names may identify locations. The report contains no asset paths or raw map XML.

If collection fails, send the exact diagnostic and `/mgstatus` messages. A read-only fallback after saving the campaign and closing Fantasy Grounds is to locate `image > id-00001 > image` in `db.xml` and `image > id-00015 > image` in `moduledb/FG Battle Maps.xml`. Copy only the image-level grid/size/root fields and every layer's direct ID, parent ID, name, type, dimensions, flags and transform including its matrix. Keep folder records, omit all token, occluder, drawing and stamp contents, and redact asset paths. Module overrides may omit inherited layers, so indicate if a record is missing or partial.

Run `lua5.1 extensions/PF1-Map-Geometry-Manager/tests/bounds_probe.lua` from the repository root. Its synthetic inputs reproduce the diagnostic strings only. The live root convention and the identity of the module ground layer still require evidence.

## Canvas and combined extent investigation

The inspected 5.1.20 references (9edd83b) use Image.getSize for dimensions. CoreRPG manager_quickmap.lua creates both a centred full image and a paint fill. manager_image_deathmarker.lua places decorative stamps on a paint layer. Neither the presence of a layer named Base nor the existence of paint establishes a playable footprint. The inspected Lua calls did not establish an independent native canvas rectangle, a root sentinel, or a rule for which tiles contribute. Engine bindings are outside that reference.

The diagnostic lists visible getter names, including potential bounds methods, without calling unknown functions. It records any extra numeric returns of Image.getSize and compares native node and control grid offsets when available. Missing names do not prove an API is absent. The native coordinate system stays fixed. Bounds minima may be negative and never become the coordinate origin.

Compare three parts of each report.

1. **Geo 0.12.4 decision** uses the unchanged production parser and projection. A zero-origin fallback remains labelled as an estimate.
2. **Candidate pixel corners** use the same matrix chain and asset dimensions for individual direct image layers. Direct tile records are tested under the image-centre hypothesis only. Corners show rotations and gaps that a rectangle hides. Direct image and tile candidates with an unresolvable ancestor are grouped by missing ID in parent space only. No grid coordinates are inferred for those groups.
3. **Combined comparison** encloses the measurable candidates. It deliberately includes possible decorations and hidden images. It may contain empty space around rotated tiles or between disjoint pieces. It does not define legal squares. Compare individual extents with the Layers panel before interpreting an outlier. Paint, stroke, fill and stamp fields are reported separately with limited metadata (up to 128 records, depth eight). Flat numeric path lists are summarised under an XY-pair hypothesis without sharing vertices. Their units, role and coverage are unverified. Unknown layer formats require additional evidence.

For an optional controlled comparison, use a disposable map. Capture it before and after translating only the ground layer, with the grid unchanged. Repeat with a second adjoining tile, then a distant decoration, and compare the native size, offsets and the combined envelope. A Quick Map using Fill is a useful paint-only control. Do not rename layers or move existing campaign artwork for the two primary captures.

This test fixture is outside Geo's src folder. It is not included in the production build. No results are applied to clipping, caches, overlays, movement or combat.

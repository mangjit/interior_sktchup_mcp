---
name: sketchup-interior-architect
description: End-to-end architectural and interior design workflow for SketchUp 2027 using the unified SketchUp MCP server. Combines Roomsmith's gated survey/strategy/critic discipline, InteriorAgent's deterministic geometric lints, and live SketchUp audit_architecture verification. Use when designing, furnishing, renovating, lighting, auditing, or preparing realistic renders in SketchUp.
---

# SketchUp Interior Architect

A disciplined, gated workflow for doing **real, buildable** interior design and architecture inside SketchUp 2027 — combining Roomsmith's design-process rigor with InteriorAgent's deterministic lints and our unified SketchUp MCP tools.

## The Gated Pipeline

```
Intake -> Survey -> Strategy -> Build (Pilot Room) -> Audit & Critic -> Full Build -> Report/Render
```

1. **Intake (Brief)**
   - Ask the user for: style/register, household/use, budget tier, and **`must_appear` items** (anything already in the model or home that must stay — never delete or hide it).
   - Inspect existing tags/materials/scenes first (`model_info`, `list_tags`, `list_components`, `list_materials`).

2. **Survey (Measure Before Designing)**
   - Measure every room's **exact clear floor Z, ceiling Z, and wall bounds** with `raytest` (never guess coordinates from memory or a screenshot).
   - **Count every opening out loud** (doors, windows, arches, voids, staircases). Mark any dimension estimated from a PDF/photo as *estimated*.
   - Keep **window/door frames on `WN-01 Windows & Doors`**, never on wall tags (`WL-01` / `PA-01`).

3. **Strategy (Distinct Directions & Scale Proof)**
   - When offering multiple design directions, ensure each differs on **4+ of 7 axes**: layout, palette, timber/stone material, lighting mood, millwork/joinery, seating typology, and budget tier.
   - Prove the scale with arithmetic before placing furniture (e.g., bed `1820` + 2 nightstands `960` + walk clearances `1200` <= room width).
   - Respect functional clearances: wardrobes/cabinets `600 mm`, appliances/islands `900 mm`, doorways/passages `>= 900 mm`.

4. **Build (3-Stage Order: Massing -> Systems -> Details)**
   - **Stage 1 — Massing & Spatial Continuity:** Build the structural shell, slabs, openings, stairs, voids, and courtyards first. Hide decor and verify with a section/cutaway + `audit_architecture` that floor connections, cantilevered support, and entry-to-room circulation actually work before adding trim or furniture.
   - **Stage 2 — Modular Facade & Systems:** Define repeating facade bays, columns, windows, louvers, and partitions from **one shared axis list** (multiples of a base module `M`) instead of chaining manual offsets that drift. Check a far end bay against the first two bays to confirm alignment and vertical stacking across floors.
   - **Stage 3 — Details, Joinery & Furnishing:** Add moldings, reveal depths, cabinet joinery, and furniture only after the shell passes audit. Reuse a single `ComponentDefinition` for repeated standard elements (windows, chairs, lights).
   - Wrap every build or major edit in a **single named Undo operation** and organize new work under a clearly named top-level group (e.g. `AI_Interior_Design_Package`) using standard tags (`EX-`, `WL-`, `PA-`, `FL-`, `DR-`, `WN-`, `ST-`, `JN-`, `SN-`, `FN-`, `LT-`, `DE-`, `RF-`).
   - Build **one pilot room or floor first** before scaling across the whole house.
   - For multi-floor slabs with staircases or double-height voids, construct **non-overlapping perimeter slab strips** around each cutout so openings are guaranteed truly hollow.
   - Separate perpendicular T-junction walls first, then place openings inside each clear segment with `>= 150-200 mm` pier clearance.
   - For logos or signage, use extruded vector outlines (`add_3d_text` or clean vector faces) rather than stair-stepped pixel blocks, and verify readability up close.

5. **Audit & Adversarial Critic (Mandatory Before Showing User)**
   - Always call **`audit_architecture`** with:
     - `min_passage_mm: 900`
     - `cutout_probes` for every stairwell, double-height void, or OTS shaft
     - `must_appear` for every retained item/group the user asked to keep
   - Fix **every `error`** (and address relevant `warning` items) at the **root source** until `status` is `"pass"` (`score == 100`).
   - Capture **visual verification screenshots** (`screenshot`, plus temporary roof-hidden cutaway scenes for multi-floor interiors and eye-level shots with `camera_set`) and run Roomsmith's 8-point critic checklist:
     1. **Openings:** Only real openings exist; no walls cutting through doors/windows.
     2. **Solid walls:** No invented openings or daylight leaking through solid walls.
     3. **Scale:** Room proportions match the real measured footprint.
     4. **Retained contents:** Every `must_appear` item is visible and intact.
     5. **Consistency:** Same materials, floor levels, and palette across all views.
     6. **Richness:** Layered textiles (rugs, pillows, throws), greenery, millwork, and warm lighting (within calm fixture budget `<= 0.3/m²`).
     7. **Register:** Matches the user's requested style (no generic hotel lobby drift).
     8. **Drawing agreement:** Cutaway plan, elevations, and eye-level views all match 100%.

6. **Deliver & Prepare for Rendering**
   - Configure **Ambient Occlusion**, realistic **afternoon sun shadows** (`shadows_set`), **PBR material maps** (`material_set_pbr`), and **HDRI Environment** (`environment_set`) where available.
   - Save named presentation scenes (`scene_manage` / `create_scenes`) and restore roof visibility before finishing.
   - Run `interior_takeoff` for a bill of quantities or `export_for_render` for Blender Cycles photoreal rendering when requested.
   - State clearly which dimensions were **measured** vs. **estimated**, and summarize every `audit_architecture` result.

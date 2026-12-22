# interior_sktchup_mcp

A single, open-source **Model Context Protocol (MCP)** server for **SketchUp 2017–2027** combining **69 typed tools** across interior design, quantity takeoffs, precision modeling, woodworking joinery, local `.skp` asset swapping, PBR materials, HDRI/shadow lighting, camera composition, rendering export, and automated architectural logic auditing.

- **Zero Python required** — runs on Node.js 18+ (`@modelcontextprotocol/sdk`).
- **Local-only & token-secured** — binds strictly to `127.0.0.1:9876` with a per-session access token.
- **Single-undo edits** — every modeling call and `run_ruby` execution wraps inside one Undo step with automatic rollback on error.
- **Built-in spatial reasoning (`audit_architecture`)** — catches duplicate groups, blocked stairwell slab cutouts, stair-vs-wall clashes, perpendicular walls cutting doors/windows, narrow passages, floating furniture, 3D overlaps, lighting starfields, and missing retained (`must_appear`) items.

---

## Tool Overview (69 Tools)

| Category | Tools |
|---|---|
| **Architecture & Spatial Audit** | `audit_architecture`, `check_model`, `check_design`, `purge_unused`, `find_entity`, `make_component`, `attributes_manage` |
| **Interior Design & Furnishing** | `create_room`, `furnish_room`, `insert_furniture` (23 pieces), `list_local_assets`, `replace_with_skp`, `setup_tags`, `interior_takeoff`, `quantity_takeoff`, `plan_symbols` |
| **Modeling & Woodworking** | `create_component` (cube/cylinder/cone/sphere), `create_box`, `create_shape`, `create_lines`, `insert_component`, `boolean_operation`, `chamfer_edge`, `fillet_edge`, `create_mortise_tenon`, `transform_entities`, `make_group`, `delete_entities`, `add_3d_text`, `add_dimension` |
| **Materials & PBR (SketchUp 2025–2027)** | `material_info`, `material_set_pbr`, `material_duplicate`, `material_texture_export`, `set_material`, `list_materials` |
| **Camera, Lighting, Styles & Scenes** | `camera_get`, `camera_set`, `shadows_set`, `environment_set`, `style_manage`, `scene_manage`, `create_scenes`, `set_view`, `screenshot` |
| **Inspection & Organization** | `ping`, `get_version`, `model_info`, `selection_info`, `list_tags`, `create_layer`, `set_tag`, `tag_folder_manage`, `list_components`, `find_components`, `get_component_info`, `select_entities` |
| **Export & File Lifecycle** | `export_for_render` (Blender Cycles), `export_png`, `export_file`, `save_model`, `open_model`, `new_model`, `undo`, `install_sketchup_bridge` |
| **Ruby Scripting & Aliases** | `run_ruby`, `eval_ruby`, `get_scene_info`, `get_selected_components` |

---

## Quick Start

### 1. Build the server & SketchUp extension
```bash
cd mcpb
npm install
npm run build
```
Outputs:
- `mcpb/dist/bundle/server/index.mjs` — bundled Node.js MCP server
- `mcpb/dist/su_mcp-1.9.0.rbz` — SketchUp extension package
- `mcpb/dist/sketchup-mcp-1.9.0.mcpb` — Claude Desktop extension bundle

### 2. Install the SketchUp Ruby bridge
Either install `mcpb/dist/su_mcp-1.9.0.rbz` via **SketchUp → Extensions → Extension Manager → Install Extension**, or call the `install_sketchup_bridge` MCP tool once connected, then restart SketchUp.

> **Unsigned extension note:** If SketchUp blocks loading, set the Extension Loading Policy (gear icon in Extension Manager) to **Approve Unidentified Extensions**.

### 3. Register in your MCP client
Add to your MCP config (Antigravity, Claude Desktop, Cursor, VS Code, etc.):
```json
{
  "mcpServers": {
    "sketchup": {
      "command": "node",
      "args": ["/absolute/path/to/interior_sktchup_mcp/mcpb/dist/bundle/server/index.mjs"],
      "env": {
        "SKETCHUP_MCP_PORT": "9876",
        "SKETCHUP_MCP_TIMEOUT": "120"
      }
    }
  }
}
```
Set `"SKETCHUP_MCP_RUN_RUBY": "false"` to disable both `run_ruby` and `eval_ruby` at the server level (also toggleable from **SketchUp → Extensions → SU MCP Bridge → Allow Ruby code**).

### 4. Verify
```bash
cd mcpb
node scripts/smoke-test.mjs
```
Expected: `tools/list: 69 tools: ...`

---

## Companion Workflow Skill
See [skills/sketchup-interior-architect/SKILL.md](skills/sketchup-interior-architect/SKILL.md) for a gated architectural & interior-design workflow (`Intake -> Survey -> Strategy -> Build -> Audit & Critic -> Render`) that pairs with `audit_architecture`.

---

## Security Model
- Binds exclusively to `127.0.0.1` (never exposed to the LAN).
- Generates a random per-session token at `<Plugins>/su_mcp/token_<port>.txt`; all mutating and read commands except `ping` require it.
- Arbitrary Ruby execution (`run_ruby` / `eval_ruby`) can be disabled in both SketchUp's menu and via `SKETCHUP_MCP_RUN_RUBY=false`.

---

## License & Credits
MIT License — see [LICENSE](LICENSE) and [NOTICE](NOTICE).

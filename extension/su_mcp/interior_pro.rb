# Interior Design & Realistic Rendering handler module for the unified SU MCP Bridge.
# Original MIT-licensed implementation using SketchUp's public Ruby API.
# Units: lengths in mm, areas in m2, angles in degrees, Z up.
module KhuongDoan
  module SuMcp
    module InteriorPro
      MM_PER_INCH = 25.4
      IN_PER_MM   = 1.0 / 25.4

      def self.model
        Sketchup.active_model
      end

      def self.to_mm(val)
        (val.to_f * MM_PER_INCH).round(2)
      end

      def self.mm(val)
        val.to_f.mm
      end

      def self.pt_mm(pt)
        [to_mm(pt.x), to_mm(pt.y), to_mm(pt.z)]
      end

      def self.point3d(arr)
        raise ArgumentError, "Point must be [x,y,z] in mm, got: #{arr.inspect}" unless arr.is_a?(Array) && arr.size >= 2
        Geom::Point3d.new(mm(arr[0]), mm(arr[1]), mm(arr[2] || 0))
      end

      def self.vec3d(arr)
        raise ArgumentError, "Vector must be [x,y,z], got: #{arr.inspect}" unless arr.is_a?(Array) && arr.size >= 3
        v = Geom::Vector3d.new(arr[0].to_f, arr[1].to_f, arr[2].to_f)
        raise ArgumentError, 'Vector must be non-zero' if v.length == 0
        v
      end

      def self.utf8(s)
        KhuongDoan::SuMcp.utf8(s)
      end

      def self.with_op(name, &block)
        KhuongDoan::SuMcp.with_operation(name, &block)
      end

      def self.find_mat!(name)
        mat = KhuongDoan::SuMcp.named(model.materials, name)
        raise ArgumentError, "Material not found: #{name}" unless mat
        mat
      end

      def self.find_by_any_id(id, id_type = 'auto')
        i = id.to_i
        m = model
        case id_type.to_s
        when 'persistent'
          m.respond_to?(:find_entity_by_persistent_id) ? m.find_entity_by_persistent_id(i) : nil
        when 'entity'
          m.find_entity_by_id(i)
        else
          ent = m.find_entity_by_id(i)
          ent ||= m.find_entity_by_persistent_id(i) if m.respond_to?(:find_entity_by_persistent_id)
          ent
        end
      end

      def self.apply_color!(mat, color)
        return if color.nil? || (color.respond_to?(:empty?) && color.empty?)
        c = KhuongDoan::SuMcp.to_color(color)
        mat.color = c if c
      end

      def self.safe_get(obj, meth)
        return nil unless obj.respond_to?(meth)
        obj.send(meth)
      rescue StandardError
        nil
      end

      def self.mat_summary(mat)
        tex = mat.texture
        info = {
          'name' => utf8(mat.name),
          'display_name' => utf8(mat.display_name),
          'color_hex' => format('#%02x%02x%02x', mat.color.red, mat.color.green, mat.color.blue),
          'color_rgb' => [mat.color.red, mat.color.green, mat.color.blue],
          'alpha' => mat.alpha.round(4),
          'use_alpha' => safe_get(mat, :use_alpha?),
          'texture' => tex ? {
            'filename' => utf8(tex.filename),
            'width_mm' => to_mm(tex.width),
            'height_mm' => to_mm(tex.height),
            'image_width_px' => tex.image_width,
            'image_height_px' => tex.image_height,
          } : nil,
        }
        pbr = {}
        %i[
          metallic_enabled? metallic_factor
          roughness_enabled? roughness_factor
          normal_enabled? normal_scale
          ao_enabled? ao_strength
          material_type workflow
        ].each do |m|
          val = safe_get(mat, m)
          pbr[m.to_s.delete_suffix('?')] = val unless val.nil?
        end
        if mat.respond_to?(:metallic_texture) && mat.metallic_texture
          pbr['metallic_texture'] = utf8(mat.metallic_texture.filename)
        end
        if mat.respond_to?(:roughness_texture) && mat.roughness_texture
          pbr['roughness_texture'] = utf8(mat.roughness_texture.filename)
        end
        if mat.respond_to?(:normal_texture) && mat.normal_texture
          pbr['normal_texture'] = utf8(mat.normal_texture.filename)
        end
        if mat.respond_to?(:ao_texture) && mat.ao_texture
          pbr['ao_texture'] = utf8(mat.ao_texture.filename)
        end
        info['pbr'] = pbr unless pbr.empty?
        info
      end

      # ------------------------------------------------------------------
      # Group A: Realistic Materials & PBR Textures
      # ------------------------------------------------------------------
      def self.material_info(p)
        if p['name'] && !p['name'].to_s.empty?
          return mat_summary(find_mat!(p['name']))
        end
        mats = model.materials.to_a.map { |m| mat_summary(m) }
        { 'count' => mats.size, 'materials' => mats }
      end

      def self.material_set_pbr(p)
        name = p['name'].to_s
        raise ArgumentError, 'Material name is required' if name.empty?
        with_op('material_set_pbr') do |m|
          mat = KhuongDoan::SuMcp.named(m.materials, name)
          created = mat.nil?
          if created
            raise ArgumentError, "Material not found: #{name} (pass create=true to create it)" unless p['create']
            mat = m.materials.add(KhuongDoan::SuMcp.nfc(name))
          end

          apply_color!(mat, p['color'])
          mat.alpha = p['alpha'].to_f.clamp(0.0, 1.0) unless p['alpha'].nil?

          if p['texture_path'] && !p['texture_path'].to_s.empty?
            tp = File.expand_path(p['texture_path'].to_s)
            raise ArgumentError, "Texture file not found: #{tp}" unless File.exist?(tp)
            mat.texture = tp
          end

          if mat.texture && (!p['tile_width_mm'].nil? || !p['tile_height_mm'].nil?)
            tw = p['tile_width_mm'] ? mm(p['tile_width_mm']) : mat.texture.width
            th = p['tile_height_mm'] ? mm(p['tile_height_mm']) : mat.texture.height
            mat.texture.size = [tw, th]
          end

          warnings = []
          # SketchUp 2025+ / 2027 PBR API (guarded cleanly for older versions)
          if !p['metallic_factor'].nil?
            if mat.respond_to?(:metallic_enabled=) && mat.respond_to?(:metallic_factor=)
              mat.metallic_enabled = true
              mat.metallic_factor = p['metallic_factor'].to_f.clamp(0.0, 1.0)
            else
              warnings << 'metallic_factor not supported in this SketchUp version'
            end
          end
          if !p['roughness_factor'].nil?
            if mat.respond_to?(:roughness_enabled=) && mat.respond_to?(:roughness_factor=)
              mat.roughness_enabled = true
              mat.roughness_factor = p['roughness_factor'].to_f.clamp(0.0, 1.0)
            else
              warnings << 'roughness_factor not supported in this SketchUp version'
            end
          end
          if !p['normal_scale'].nil? && mat.respond_to?(:normal_scale=)
            mat.normal_scale = p['normal_scale'].to_f
          end
          if !p['ao_strength'].nil? && mat.respond_to?(:ao_strength=)
            mat.ao_strength = p['ao_strength'].to_f.clamp(0.0, 1.0)
          end
          {
            'metallic_texture' => %i[metallic_enabled= metallic_texture=],
            'roughness_texture' => %i[roughness_enabled= roughness_texture=],
            'normal_texture' => %i[normal_enabled= normal_texture=],
            'ao_texture' => %i[ao_enabled= ao_texture=],
          }.each do |key, (en_m, tex_m)|
            next unless p[key] && !p[key].to_s.empty?
            fp = File.expand_path(p[key].to_s)
            raise ArgumentError, "#{key} file not found: #{fp}" unless File.exist?(fp)
            if mat.respond_to?(tex_m)
              mat.send(en_m, true) if mat.respond_to?(en_m)
              mat.send(tex_m, fp)
            else
              warnings << "#{key} not supported in this SketchUp version"
            end
          end

          res = mat_summary(mat)
          res['created'] = created
          res['warnings'] = warnings unless warnings.empty?
          res
        end
      end

      def self.material_duplicate(p)
        src_name = p['source'].to_s
        new_name = p['new_name'].to_s
        raise ArgumentError, 'source and new_name are required' if src_name.empty? || new_name.empty?
        src = find_mat!(src_name)
        raise ArgumentError, "Material already exists: #{new_name}" if KhuongDoan::SuMcp.named(model.materials, new_name)

        with_op('material_duplicate') do |m|
          dst = m.materials.add(KhuongDoan::SuMcp.nfc(new_name))
          dst.color = src.color
          dst.alpha = src.alpha
          if src.texture
            tmp = File.join(Dir.tmpdir, "su_mcp_dup_#{Time.now.to_i}_#{rand(9999)}.png")
            begin
              src.texture.write(tmp)
              if File.exist?(tmp) && File.size(tmp) > 0
                dst.texture = tmp
                dst.texture.size = [src.texture.width, src.texture.height] if dst.texture
              end
            ensure
              File.delete(tmp) if File.exist?(tmp)
            end
          end
          apply_color!(dst, p['color'])
          dst.alpha = p['alpha'].to_f.clamp(0.0, 1.0) unless p['alpha'].nil?
          if dst.texture && (!p['tile_width_mm'].nil? || !p['tile_height_mm'].nil?)
            tw = p['tile_width_mm'] ? mm(p['tile_width_mm']) : dst.texture.width
            th = p['tile_height_mm'] ? mm(p['tile_height_mm']) : dst.texture.height
            dst.texture.size = [tw, th]
          end
          mat_summary(dst)
        end
      end

      def self.material_texture_export(p)
        mat = find_mat!(p['name'].to_s)
        raise ArgumentError, "Material '#{mat.name}' has no diffuse texture" unless mat.texture
        out = File.expand_path(p['path'].to_s)
        KhuongDoan::SuMcp.ensure_parent_dir(out)
        ok = mat.texture.write(out)
        raise "Failed to write texture to #{out}" unless ok && File.exist?(out)
        {
          'name' => utf8(mat.name),
          'path' => out,
          'bytes' => File.size(out),
          'width_mm' => to_mm(mat.texture.width),
          'height_mm' => to_mm(mat.texture.height),
        }
      end

      # ------------------------------------------------------------------
      # Group B: Camera, Composition, Shadows & HDRI Environments
      # ------------------------------------------------------------------
      def self.camera_hash(cam)
        h = {
          'eye_mm' => pt_mm(cam.eye),
          'target_mm' => pt_mm(cam.target),
          'up' => cam.up.to_a.map { |c| c.round(4) },
          'perspective' => cam.perspective?,
          'aspect_ratio' => cam.aspect_ratio.round(4),
        }
        if cam.perspective?
          h['fov_deg'] = cam.fov.round(2)
          h['focal_length_mm'] = cam.focal_length.round(2) if cam.respond_to?(:focal_length)
        else
          h['height_mm'] = to_mm(cam.height)
        end
        h
      end

      def self.camera_get(_p)
        camera_hash(model.active_view.camera)
      end

      def self.camera_set(p)
        view = model.active_view
        cam = view.camera
        eye = p['eye'] ? point3d(p['eye']) : cam.eye
        target = p['target'] ? point3d(p['target']) : cam.target
        up = p['up'] ? vec3d(p['up']) : cam.up
        new_cam = Sketchup::Camera.new(eye, target, up)
        persp = p.key?('perspective') ? !!p['perspective'] : cam.perspective?
        new_cam.perspective = persp
        if persp && !p['fov_deg'].nil?
          new_cam.fov = p['fov_deg'].to_f.clamp(1.0, 120.0)
        elsif persp && !p['focal_length_mm'].nil? && new_cam.respond_to?(:focal_length=)
          new_cam.focal_length = p['focal_length_mm'].to_f.clamp(8.0, 500.0)
        elsif !persp && !p['height_mm'].nil?
          new_cam.height = mm(p['height_mm'])
        end
        new_cam.aspect_ratio = p['aspect_ratio'].to_f if !p['aspect_ratio'].nil? && p['aspect_ratio'].to_f >= 0
        view.camera = new_cam
        view.invalidate

        scene_updated = nil
        if p['save_as_scene'] && !p['save_as_scene'].to_s.empty?
          sname = p['save_as_scene'].to_s
          pages = model.pages
          pg = pages[sname] || pages.add(sname)
          pg.camera.set(new_cam.eye, new_cam.target, new_cam.up)
          pg.camera.perspective = new_cam.perspective?
          pg.camera.fov = new_cam.fov if new_cam.perspective?
          pg.update(1) # camera flag
          scene_updated = utf8(pg.name)
        end

        res = camera_hash(view.camera)
        res['scene_saved'] = scene_updated if scene_updated
        res
      end

      def self.shadows_set(p)
        si = model.shadow_info
        if p['read_only'] || p.empty?
          return {
            'display_shadows' => si['DisplayShadows'],
            'shadow_time' => si['ShadowTime'].to_s,
            'utc_offset_hours' => (si['TZOffset'].to_f / 3600.0).round(2),
            'light' => si['Light'],
            'dark' => si['Dark'],
            'use_sun_for_all_shading' => si['UseSunForAllShading'],
            'display_on_ground_plane' => si['DisplayOnGroundPlane'],
          }
        end
        si['DisplayShadows'] = !!p['display_shadows'] unless p['display_shadows'].nil?
        si['UseSunForAllShading'] = !!p['use_sun_for_all_shading'] unless p['use_sun_for_all_shading'].nil?
        si['DisplayOnGroundPlane'] = !!p['display_on_ground_plane'] unless p['display_on_ground_plane'].nil?
        si['Light'] = p['light'].to_i.clamp(0, 100) unless p['light'].nil?
        si['Dark'] = p['dark'].to_i.clamp(0, 100) unless p['dark'].nil?
        si['TZOffset'] = (p['utc_offset_hours'].to_f * 3600.0) unless p['utc_offset_hours'].nil?

        if p['month'] || p['day'] || p['hour'] || p['minute']
          cur = si['ShadowTime'] || Time.now
          yr = (p['year'] || cur.year).to_i
          mo = (p['month'] || cur.month).to_i.clamp(1, 12)
          dy = (p['day'] || cur.day).to_i.clamp(1, 28)
          hr = (p['hour'] || cur.hour).to_i.clamp(0, 23)
          mn = (p['minute'] || cur.min).to_i.clamp(0, 59)
          si['ShadowTime'] = Time.utc(yr, mo, dy, hr, mn, 0)
        end
        model.active_view.invalidate
        {
          'display_shadows' => si['DisplayShadows'],
          'shadow_time' => si['ShadowTime'].to_s,
          'utc_offset_hours' => (si['TZOffset'].to_f / 3600.0).round(2),
          'light' => si['Light'],
          'dark' => si['Dark'],
          'use_sun_for_all_shading' => si['UseSunForAllShading'],
          'display_on_ground_plane' => si['DisplayOnGroundPlane'],
        }
      end

      def self.environment_set(p)
        return { 'supported' => false, 'note' => 'Environments API requires SketchUp 2025 or later.' } unless model.respond_to?(:environments)
        envs = model.environments
        action = (p['action'] || 'list').to_s

        case action
        when 'add_hdr'
          fp = File.expand_path(p['path'].to_s)
          raise ArgumentError, "HDR/EXR environment file not found: #{fp}" unless File.exist?(fp)
          env = envs.add(p['name'] || File.basename(fp, '.*'), fp)
          env.rotation = p['rotation_deg'].to_f if !p['rotation_deg'].nil? && env.respond_to?(:rotation=)
          env.use_sun = !!p['use_sun'] if !p['use_sun'].nil? && env.respond_to?(:use_sun=)
          envs.current = env if p['activate'] != false && envs.respond_to?(:current=)
        when 'activate'
          raise ArgumentError, 'Environment name is required' unless p['name']
          target = envs.find { |e| utf8(e.name).casecmp?(p['name'].to_s) }
          raise ArgumentError, "Environment not found: #{p['name']}" unless target
          target.rotation = p['rotation_deg'].to_f if !p['rotation_deg'].nil? && target.respond_to?(:rotation=)
          target.use_sun = !!p['use_sun'] if !p['use_sun'].nil? && target.respond_to?(:use_sun=)
          envs.current = target
        when 'update'
          target = p['name'] ? envs.find { |e| utf8(e.name).casecmp?(p['name'].to_s) } : safe_get(envs, :current)
          raise ArgumentError, 'No active or matching environment found' unless target
          target.rotation = p['rotation_deg'].to_f if !p['rotation_deg'].nil? && target.respond_to?(:rotation=)
          target.use_sun = !!p['use_sun'] if !p['use_sun'].nil? && target.respond_to?(:use_sun=)
        when 'clear'
          envs.current = nil if envs.respond_to?(:current=)
        end

        cur = safe_get(envs, :current)
        {
          'supported' => true,
          'current' => cur ? utf8(cur.name) : nil,
          'environments' => envs.map { |e| { 'name' => utf8(e.name), 'rotation_deg' => safe_get(e, :rotation), 'use_sun' => safe_get(e, :use_sun?) } },
        }
      end

      # ------------------------------------------------------------------
      # Group C: Styles, Scenes & Tag Folders
      # ------------------------------------------------------------------
      def self.style_manage(p)
        styles = model.styles
        action = (p['action'] || 'list').to_s
        case action
        when 'activate'
          name = p['name'].to_s
          st = styles.find { |s| utf8(s.name).casecmp?(name) }
          raise ArgumentError, "Style not found: #{name}" unless st
          styles.selected_style = st
        when 'import'
          fp = File.expand_path(p['path'].to_s)
          raise ArgumentError, "Style file not found: #{fp}" unless File.exist?(fp)
          styles.add_style(fp, p['activate'] != false)
        when 'purge'
          styles.purge_unused
        when 'set_render_options'
          ro = model.rendering_options
          %w[
            EdgeDisplayMode DisplayProfiles DisplayColorByLayer ModelTransparency
            XRay DisplaySketchAxes AmbientOcclusion AmbientOcclusionDistance AmbientOcclusionIntensity
            DisplayFog FogUseBkColor
          ].each do |k|
            next unless p.key?(k) && ro.keys.include?(k)
            ro[k] = p[k]
          end
          styles.update_selected_style if p['update_style']
          model.active_view.invalidate
        end
        sel = styles.selected_style
        {
          'active' => sel ? utf8(sel.name) : nil,
          'styles' => styles.map { |s| { 'name' => utf8(s.name), 'description' => utf8(safe_get(s, :description).to_s) } },
          'ambient_occlusion' => model.rendering_options['AmbientOcclusion'],
        }
      end

      def self.scene_manage(p)
        pages = model.pages
        action = (p['action'] || 'list').to_s
        case action
        when 'update'
          pg = pages[p['name'].to_s]
          raise ArgumentError, "Scene not found: #{p['name']}" unless pg
          pg.update
        when 'rename'
          pg = pages[p['name'].to_s]
          raise ArgumentError, "Scene not found: #{p['name']}" unless pg
          raise ArgumentError, 'new_name is required' unless p['new_name']
          pg.name = p['new_name'].to_s
        when 'delete'
          pg = pages[p['name'].to_s]
          raise ArgumentError, "Scene not found: #{p['name']}" unless pg
          pages.erase(pg)
        when 'reorder'
          pg = pages[p['name'].to_s]
          raise ArgumentError, "Scene not found: #{p['name']}" unless pg
          idx = p['to_index'].to_i.clamp(0, [pages.count - 1, 0].max)
          pages.reorder(pg, idx) if pages.respond_to?(:reorder)
        when 'activate'
          pg = pages[p['name'].to_s]
          raise ArgumentError, "Scene not found: #{p['name']}" unless pg
          pages.selected_page = pg
        end
        {
          'count' => pages.count,
          'selected' => pages.selected_page ? utf8(pages.selected_page.name) : nil,
          'scenes' => pages.map.with_index { |pg, i|
            { 'index' => i, 'name' => utf8(pg.name), 'use_camera' => pg.use_camera?, 'use_shadow_info' => pg.use_shadow_info?, 'use_hidden_layers' => pg.use_hidden_layers? }
          },
        }
      end

      def self.tag_folder_manage(p)
        layers = model.layers
        return { 'supported' => false, 'note' => 'Tag folders require SketchUp 2021+.' } unless layers.respond_to?(:folders)
        action = (p['action'] || 'list').to_s
        with_op('tag_folder_manage') do |_m|
          case action
          when 'create'
            raise ArgumentError, 'Folder name is required' if p['name'].to_s.empty?
            existing = layers.folders.find { |f| utf8(f.name) == p['name'].to_s }
            existing || layers.add_folder(p['name'].to_s)
          when 'move_tags'
            folder = layers.folders.find { |f| utf8(f.name) == p['name'].to_s } || layers.add_folder(p['name'].to_s)
            Array(p['tags']).each do |tn|
              tag = KhuongDoan::SuMcp.named(layers, tn)
              folder.add_layer(tag) if tag
            end
          when 'purge_empty'
            layers.folders.to_a.each { |f| layers.remove_folder(f) if f.layers.empty? && f.folders.empty? }
          end
        end
        {
          'folders' => layers.folders.map { |f| { 'name' => utf8(f.name), 'tags' => f.layers.map { |l| utf8(l.name) } } },
        }
      end

      # ------------------------------------------------------------------
      # Group D: Precision Architecture & Model Editing
      # ------------------------------------------------------------------
      def self.find_entity(p)
        ids = p['ids'] ? Array(p['ids']) : (p['id'] ? [p['id']] : [])
        raise ArgumentError, 'id or ids is required' if ids.empty?
        id_type = p['id_type'] || 'auto'
        found = []
        missing = []
        ids.each do |id|
          ent = find_by_any_id(id, id_type)
          if ent
            h = KhuongDoan::SuMcp.entity_summary(ent)
            if ent.attribute_dictionaries
              h['attribute_dictionaries'] = ent.attribute_dictionaries.map(&:name)
            end
            found << h
          else
            missing << id
          end
        end
        { 'found' => found, 'missing' => missing }
      end

      def self.make_component(p)
        with_op('make_component') do |m|
          if p['action'] == 'make_unique'
            ents = KhuongDoan::SuMcp.find_entities(p)
            done = ents.map do |e|
              next unless e.respond_to?(:make_unique)
              e.make_unique
              KhuongDoan::SuMcp.entity_summary(e)
            end.compact
            return { 'unique' => done }
          end

          ents = KhuongDoan::SuMcp.find_entities(p)
          if ents.size == 1 && ents.first.is_a?(Sketchup::Group)
            inst = ents.first.to_component
          else
            grp = m.active_entities.add_group(ents)
            inst = grp.to_component
          end
          inst.definition.name = p['name'].to_s if p['name'] && !p['name'].to_s.empty?
          inst.definition.description = p['description'].to_s if p['description']
          inst.definition.behavior.cuts_opening = !!p['cuts_opening'] unless p['cuts_opening'].nil?
          KhuongDoan::SuMcp.apply_common(inst, p)
          KhuongDoan::SuMcp.entity_summary(inst)
        end
      end

      def self.attributes_manage(p)
        target = if p['id']
                   find_by_any_id(p['id'], p['id_type'] || 'auto') || raise(ArgumentError, "Entity not found: #{p['id']}")
                 else
                   model
                 end
        action = (p['action'] || 'list').to_s
        dict = p['dictionary'].to_s

        case action
        when 'list'
          dicts = {}
          if target.attribute_dictionaries
            target.attribute_dictionaries.each do |d|
              next if !dict.empty? && d.name != dict
              dicts[d.name] = d.to_h
            end
          end
          return { 'dictionaries' => dicts }
        when 'get'
          raise ArgumentError, 'dictionary and key are required' if dict.empty? || p['key'].to_s.empty?
          return { 'dictionary' => dict, 'key' => p['key'], 'value' => target.get_attribute(dict, p['key'].to_s) }
        when 'set'
          raise ArgumentError, 'dictionary and key are required' if dict.empty? || p['key'].to_s.empty?
          with_op('set_attribute') { target.set_attribute(dict, p['key'].to_s, p['value']) }
          return { 'dictionary' => dict, 'key' => p['key'], 'value' => target.get_attribute(dict, p['key'].to_s) }
        when 'delete'
          raise ArgumentError, 'dictionary is required' if dict.empty?
          with_op('delete_attribute') do
            if p['key'] && !p['key'].to_s.empty?
              target.delete_attribute(dict, p['key'].to_s)
            else
              target.delete_attribute(dict)
            end
          end
          return { 'ok' => true, 'dictionary' => dict, 'key' => p['key'] }
        else
          raise ArgumentError, "Unknown action: #{action}"
        end
      end

      def self.add_3d_text(p)
        txt = p['text'].to_s
        raise ArgumentError, 'text is required' if txt.empty?
        with_op('add_3d_text') do |m|
          grp = m.active_entities.add_group
          font = p['font'] || 'Arial'
          bold = !!p['bold']
          italic = !!p['italic']
          height = mm(p['height_mm'] || 200)
          depth = mm(p['extrusion_mm'] || 20)
          align = case p['align'].to_s
                  when 'center' then TextAlignCenter
                  when 'right' then TextAlignRight
                  else TextAlignLeft
                  end
          grp.entities.add_3d_text(txt, align, font, bold, italic, height, 0.0, 0.0, true, depth)
          grp.transform!(Geom::Transformation.translation(point3d(p['position']))) if p['position']
          grp.name = p['name'] || "Text: #{txt[0, 30]}"
          KhuongDoan::SuMcp.apply_common(grp, p)
          KhuongDoan::SuMcp.entity_summary(grp)
        end
      end

      def self.add_dimension(p)
        pt1 = point3d(p['start'])
        pt2 = point3d(p['end'])
        off = p['offset'] ? Geom::Vector3d.new(mm(p['offset'][0]), mm(p['offset'][1]), mm(p['offset'][2] || 0)) : Geom::Vector3d.new(0, 0, mm(300))
        with_op('add_dimension') do |m|
          dim = m.active_entities.add_dimension_linear(pt1, pt2, off)
          dim.layer = KhuongDoan::SuMcp.get_tag(p['tag'], p['tag_style']) if p['tag']
          {
            'id' => dim.entityID,
            'type' => dim.typename,
            'text' => utf8(dim.text),
            'start_mm' => pt_mm(pt1),
            'end_mm' => pt_mm(pt2),
            'length_mm' => to_mm(pt1.distance(pt2)),
          }
        end
      end

      # ------------------------------------------------------------------
      # Group E: Spatial & Architectural Logic Audit (raytest + collisions)
      # ------------------------------------------------------------------
      def self.collect_groups(ents, xform = Geom::Transformation.new, path = [], out = [])
        ents.each do |e|
          next unless e.is_a?(Sketchup::Group)
          next if e.hidden?
          gx = xform * e.transformation
          gpath = path + [utf8(e.name)]
          out << { group: e, xform: gx, path: gpath.join('/') }
          collect_groups(e.entities, gx, gpath, out)
        end
        out
      end

      def self.world_bb(entry)
        bb = Geom::BoundingBox.new
        entry[:group].bounds.tap do |lb|
          (0..7).each { |i| bb.add(entry[:xform] * lb.corner(i)) } unless lb.empty?
        end
        bb
      end

      def self.bb_overlap_vol_mm3(a, b)
        dx = [a.max.x, b.max.x].min - [a.min.x, b.min.x].max
        dy = [a.max.y, b.max.y].min - [a.min.y, b.min.y].max
        dz = [a.max.z, b.max.z].min - [a.min.z, b.min.z].max
        return 0.0 if dx <= 0.1.mm || dy <= 0.1.mm || dz <= 0.1.mm
        ((dx * MM_PER_INCH) * (dy * MM_PER_INCH) * (dz * MM_PER_INCH)).round(0)
      end

      def self.audit_architecture(p)
        m = model
        issues = []
        checks = {}
        all = collect_groups(m.entities)

        # 1. Duplicate / orphaned top-level groups
        top_names = m.entities.grep(Sketchup::Group).map { |g| utf8(g.name) }.reject(&:empty?)
        dups = top_names.group_by(&:itself).select { |_, v| v.size > 1 }.keys
        checks['top_level_groups'] = m.entities.grep(Sketchup::Group).size
        checks['duplicate_top_level_names'] = dups
        dups.each do |dn|
          issues << { 'severity' => 'error', 'code' => 'DUPLICATE_TOP_GROUP', 'message' => "Multiple top-level groups share the name '#{dn}'." }
        end

        # 2. Identify stairs, slabs & walls
        stairs = all.select { |x| x[:group].name =~ /stair/i && x[:group].entities.grep(Sketchup::Group).any? }
        slabs  = all.select { |x| x[:group].name =~ /slab|floor_finish|ff_finish/i }
        checks['stair_groups_found'] = stairs.map { |s| s[:path] }
        checks['slab_groups_found']  = slabs.size

        # 3. Stairwell raytest cutout check (checks for slabs blocking stairs above!)
        stair_checks = []
        stairs.each do |st|
          bb = world_bb(st)
          next if bb.empty?
          cx = (bb.min.x + bb.max.x) * 0.5
          cy = (bb.min.y + bb.max.y) * 0.5
          # Sample 4 interior quadrants of the stairwell footprint at 1500mm above the stair top
          probe_z = bb.max.z + 1500.mm
          sample_pts = [
            [bb.min.x + (bb.max.x - bb.min.x) * 0.25, bb.min.y + (bb.max.y - bb.min.y) * 0.35],
            [bb.min.x + (bb.max.x - bb.min.x) * 0.75, bb.min.y + (bb.max.y - bb.min.y) * 0.35],
            [bb.min.x + (bb.max.x - bb.min.x) * 0.25, bb.min.y + (bb.max.y - bb.min.y) * 0.70],
            [bb.min.x + (bb.max.x - bb.min.x) * 0.75, bb.min.y + (bb.max.y - bb.min.y) * 0.70]
          ]
          sample_pts.each_with_index do |(sx, sy), idx|
            hit = m.raytest([Geom::Point3d.new(sx, sy, probe_z), Geom::Vector3d.new(0, 0, -1)], true)
            next unless hit
            hit_names = hit[1].map { |e| e.respond_to?(:name) ? utf8(e.name) : '' }.reject(&:empty?)
            hit_z = to_mm(hit[0].z)
            blocked = hit_names.any? { |n| n =~ /slab|ff_finish|floor_finish/i } && hit_z >= to_mm(bb.max.z) - 50
            stair_checks << {
              'stair' => st[:path],
              'sample' => idx + 1,
              'hit_z_mm' => hit_z,
              'hit_path' => hit_names,
              'blocked_by_slab' => blocked,
            }
            if blocked
              issues << {
                'severity' => 'error',
                'code' => 'SLAB_BLOCKS_STAIRWELL',
                'message' => "Stairwell '#{st[:path]}' sample ##{idx + 1} is blocked by '#{hit_names.join('/')}' at z=#{hit_z} mm (missing slab cutout)."
              }
            end
          end
        end
        checks['stair_cutout_probes'] = stair_checks

        # 4. Stair-step vs non-stair wall/group overlap check
        wall_candidates = all.select do |x|
          ln = x[:group].layer ? x[:group].layer.name : ''
          ln =~ /WL-|PA-|wall/i && x[:group].entities.grep(Sketchup::Face).any?
        end
        overlap_hits = []
        stairs.each do |st|
          # Check individual stair treads/steps inside st
          step_groups = st[:group].entities.grep(Sketchup::Group).map do |sg|
            { group: sg, xform: st[:xform] * sg.transformation, path: "#{st[:path]}/#{utf8(sg.name)}" }
          end
          step_groups.each do |sg|
            sbb = world_bb(sg)
            next if sbb.empty?
            wall_candidates.each do |wc|
              wbb = world_bb(wc)
              next if wbb.empty?
              vol = bb_overlap_vol_mm3(sbb, wbb)
              if vol > 50_000 # ignore tiny edge-touching tolerances (< 50 cm3)
                overlap_hits << { 'stair_part' => sg[:path], 'wall' => wc[:path], 'overlap_mm3' => vol }
                break if overlap_hits.size >= 10
              end
            end
          end
        end
        checks['stair_wall_overlaps'] = overlap_hits
        overlap_hits.each do |ov|
          issues << {
            'severity' => 'error',
            'code' => 'STAIR_HITS_WALL',
            'message' => "Stair part '#{ov['stair_part']}' overlaps wall '#{ov['wall']}' (#{ov['overlap_mm3']} mm3)."
          }
        end

        # 5. Wall-through-opening collision check (glass/door panels vs interior/exterior wall panels)
        open_panels = all.select do |x|
          mat = x[:group].material ? x[:group].material.name : ''
          (mat =~ /glass|walnut door/i) && !(x[:group].name =~ /railing|balcony|wardrobe|louver|pergola|soffit/i) &&
            x[:group].entities.grep(Sketchup::Face).any?
        end
        opening_hits = []
        open_panels.each do |op|
          obb = world_bb(op)
          next if obb.empty?
          wall_candidates.each do |wc|
            wbb = world_bb(wc)
            next if wbb.empty?
            # Ignore same-axis coplanar piers/headers; flag perpendicular walls punching through the opening!
            op_thin_x = (obb.max.x - obb.min.x) < (obb.max.y - obb.min.y)
            wc_thin_x = (wbb.max.x - wbb.min.x) < (wbb.max.y - wbb.min.y)
            next if op_thin_x == wc_thin_x
            vol = bb_overlap_vol_mm3(obb, wbb)
            if vol > 20_000
              opening_hits << { 'opening' => op[:path], 'wall' => wc[:path], 'overlap_mm3' => vol }
              break if opening_hits.size >= 15
            end
          end
        end
        checks['wall_opening_overlaps'] = opening_hits
        opening_hits.each do |oh|
          issues << {
            'severity' => 'error',
            'code' => 'WALL_BLOCKS_OPENING',
            'message' => "Wall '#{oh['wall']}' intersects door/window '#{oh['opening']}' (#{oh['overlap_mm3']} mm3)."
          }
        end

        # 6. Doorway clearance / narrow passage check (horizontal raytest both sides at waist/chest height)
        door_checks = []
        min_clear_mm = (p['min_passage_mm'] || 900.0).to_f
        door_panels = all.select { |x| x[:group].name == 'Door_Leaf' && x[:group].entities.grep(Sketchup::Face).any? }
        door_panels.each do |dp|
          dbb = world_bb(dp)
          next if dbb.empty?
          cx = (dbb.min.x + dbb.max.x) * 0.5
          cy = (dbb.min.y + dbb.max.y) * 0.5
          cz = dbb.min.z + 1000.mm # waist/chest probe height
          dx = dbb.max.x - dbb.min.x
          dy = dbb.max.y - dbb.min.y
          # Probe perpendicular to the thin axis of the door leaf
          dirs = if dx < dy
                   [['west', Geom::Vector3d.new(-1, 0, 0), dbb.min.x - 10.mm], ['east', Geom::Vector3d.new(1, 0, 0), dbb.max.x + 10.mm]]
                 else
                   [['south', Geom::Vector3d.new(0, -1, 0), dbb.min.y - 10.mm], ['north', Geom::Vector3d.new(0, 1, 0), dbb.max.y + 10.mm]]
                 end
          dirs.each do |side, vec, start_coord|
            origin = dx < dy ? Geom::Point3d.new(start_coord, cy, cz) : Geom::Point3d.new(cx, start_coord, cz)
            hit = m.raytest([origin, vec], true)
            next unless hit
            dist_mm = to_mm(origin.distance(hit[0]))
            hit_names = hit[1].map { |e| e.respond_to?(:name) ? utf8(e.name) : '' }.reject(&:empty?)
            # Ignore if hitting a parallel door frame within 80 mm (the door's own jamb/casing)
            next if dist_mm < 80.0
            ok = dist_mm >= min_clear_mm
            door_checks << { 'door' => dp[:path], 'side' => side, 'clearance_mm' => dist_mm, 'hit' => hit_names.last, 'ok' => ok }
            unless ok
              issues << {
                'severity' => 'warning',
                'code' => 'PASSAGE_TOO_NARROW',
                'message' => "Door '#{dp[:path]}' has only #{dist_mm} mm clear on its #{side} side (blocked by '#{hit_names.join('/')}', minimum #{min_clear_mm.round} mm).",
                'fix_hint' => "Shift the opposing wall or relocate this doorway so clear circulation depth is >= #{min_clear_mm.round} mm."
              }
            end
          end
        end
        checks['door_clearance_probes'] = door_checks

        # 7. InteriorAgent-inspired deterministic lints: floater/sunk, 3D furniture overlap,
        #    category functional clearance, and lighting starfield density.
        float_tol_mm = 50.0
        embed_tol_mm = 50.0
        furn_items = all.select do |x|
          ln = x[:group].layer ? x[:group].layer.name : ''
          nm = utf8(x[:group].name)
          (ln =~ /FN-|JN-|SN-/i || nm =~ /bed|sofa|table|chair|wardrobe|vanity|wc|cabinet|dresser|island|desk|fridge|oven|stove|dishwasher/i) &&
            !(nm =~ /rug|mirror|tv|screen|wall|panel|art|lamp|pendant|chandelier|light|shower_glass|interior|bedroom|living|dining|bathroom|package|floor/i) &&
            x[:group].entities.grep(Sketchup::Face).any?
        end
        # Deduplicate nested parent/child groups: keep leaf-most named items or items without furn_items children
        furn_paths = furn_items.map { |f| f[:path] }
        furn_leaves = furn_items.reject { |f| furn_paths.any? { |fp| fp.start_with?("#{f[:path]}/") } }

        floater_hits = []
        furn_leaves.each do |fi|
          fbb = world_bb(fi)
          next if fbb.empty?
          nm = utf8(fi[:group].name)
          next if nm =~ /wall_hung|floating|vanity|mirror|hob|sink|upper/i
          cx = (fbb.min.x + fbb.max.x) * 0.5
          cy = (fbb.min.y + fbb.max.y) * 0.5
          # Probe straight down from slightly above the bottom face (check floor directly beneath)
          ray_start = Geom::Point3d.new(cx, cy, fbb.min.z - 5.mm)
          hit = m.raytest([ray_start, Geom::Vector3d.new(0, 0, -1)], true)
          next unless hit
          gap_mm = to_mm(fbb.min.z - hit[0].z)
          if gap_mm > float_tol_mm && gap_mm < 600.0 # > 600mm is likely intentionally wall-mounted or upper level
            floater_hits << { 'item' => fi[:path], 'gap_mm' => gap_mm.round(1), 'state' => 'floating' }
            issues << {
              'severity' => 'warning',
              'code' => 'FURNITURE_FLOATING',
              'message' => "'#{fi[:path]}' floats #{gap_mm.round(1)} mm above the surface beneath it.",
              'fix_hint' => "Lower this item by #{gap_mm.round(1)} mm so it rests flush on the floor."
            }
          end
        end
        checks['floater_checks'] = { 'items_probed' => furn_leaves.size, 'floating' => floater_hits }

        # 3D Furniture-vs-Furniture / Joinery Overlap (all 3 axes > 50mm)
        furn_overlaps = []
        furn_leaves.each_with_index do |a, i|
          abb = world_bb(a)
          next if abb.empty?
          ((i + 1)...furn_leaves.size).each do |j|
            b = furn_leaves[j]
            next if a[:path].start_with?("#{b[:path]}/") || b[:path].start_with?("#{a[:path]}/")
            bbb = world_bb(b)
            next if bbb.empty?
            ox = to_mm([abb.max.x, bbb.max.x].min - [abb.min.x, bbb.min.x].max)
            oy = to_mm([abb.max.y, bbb.max.y].min - [abb.min.y, bbb.min.y].max)
            oz = to_mm([abb.max.z, bbb.max.z].min - [abb.min.z, bbb.min.z].max)
            next if ox <= embed_tol_mm || oy <= embed_tol_mm || oz <= embed_tol_mm
            furn_overlaps << { 'a' => a[:path], 'b' => b[:path], 'overlap_mm' => [ox.round, oy.round, oz.round] }
            issues << {
              'severity' => 'warning',
              'code' => 'FURNITURE_OVERLAP_3D',
              'message' => "'#{a[:path]}' and '#{b[:path]}' overlap in 3D by #{ox.round}x#{oy.round}x#{oz.round} mm.",
              'fix_hint' => 'Separate these two items, adjust height, or shrink one of them.'
            }
            break if furn_overlaps.size >= 15
          end
          break if furn_overlaps.size >= 15
        end
        checks['furniture_overlaps_3d'] = furn_overlaps

        # Lighting starfield check (> 0.3 fixtures/m2 with floor >= 8 fixtures)
        lights = all.select do |x|
          ln = x[:group].layer ? x[:group].layer.name : ''
          nm = utf8(x[:group].name)
          (ln =~ /LT-/i || nm =~ /pendant|chandelier|ceiling_light/i) && !(nm =~ /lamp|mirror|linear/i)
        end
        light_paths = lights.map { |l| l[:path] }
        light_leaves = lights.reject { |l| light_paths.any? { |lp| lp.start_with?("#{l[:path]}/") } }
        mbb = m.bounds
        area_m2 = mbb.empty? ? 0.0 : ((mbb.width * 25.4 / 1000.0) * (mbb.height * 25.4 / 1000.0))
        light_cap = [8, (area_m2 * 0.3).round].max
        if light_leaves.size > light_cap
          issues << {
            'severity' => 'warning',
            'code' => 'LIGHTING_STARFIELD',
            'message' => "#{light_leaves.size} ceiling fixtures exceed the calm budget (~#{light_cap}) for #{area_m2.round(1)} m2.",
            'fix_hint' => 'Reduce ceiling fixture density to <= 0.3 fixtures per m2.'
          }
        end
        checks['lighting_density'] = { 'fixtures' => light_leaves.size, 'budget_cap' => light_cap, 'model_footprint_m2' => area_m2.round(1) }

        # Category functional clearance recommendations (adapted from IDSDL/default_constraints.py)
        clearance_rules = [
          [/\b(wardrobe|armoire|cabinet|dresser|sideboard|credenza|bookshelf|bookcase|cupboard)\b/i, 600, 'front'],
          [/\b(refrigerator|fridge|freezer|oven|stove|range|dishwasher|washer|dryer)\b/i, 900, 'front'],
          [/\b(island|bar counter|reception desk|service counter)\b/i, 900, 'front'],
          [/\b(display case|showcase|vitrine)\b/i, 750, 'front'],
          [/\b(fireplace)\b/i, 800, 'front'],
          [/\b(piano)\b/i, 900, 'front'],
          [/\b(pool table|billiard|snooker)\b/i, 1300, 'all'],
        ]
        matched_clearances = []
        furn_leaves.each do |fi|
          nm = utf8(fi[:group].name)
          rule = clearance_rules.find { |rx, _, _| nm =~ rx }
          matched_clearances << { 'item' => fi[:path], 'min_mm' => rule[1], 'side' => rule[2] } if rule
        end
        checks['category_clearance_rules'] = matched_clearances

        # 8. Roomsmith-inspired must_appear retention check (retained items must stay visible!)
        must_items = Array(p['must_appear']).map { |s| s.to_s.strip }.reject(&:empty?)
        must_results = []
        must_items.each do |req|
          rx = Regexp.new(Regexp.escape(req), Regexp::IGNORECASE)
          found = all.any? { |x| utf8(x[:group].name) =~ rx } ||
                  m.entities.grep(Sketchup::ComponentInstance).any? { |c| !c.hidden? && (utf8(c.name) =~ rx || utf8(c.definition.name) =~ rx) }
          must_results << { 'item' => req, 'present' => found }
          unless found
            issues << {
              'severity' => 'error',
              'code' => 'MISSING_MUST_APPEAR',
              'message' => "Required retained item '#{req}' was not found (or is hidden) in the model.",
              'fix_hint' => "Restore or unhide '#{req}' before completing the design."
            }
          end
        end
        checks['must_appear'] = must_results unless must_results.empty?

        # 9. Optional custom cutout probes: [[x_mm, y_mm, z_start_mm, max_expected_z_mm], ...]
        custom_probes = []
        Array(p['cutout_probes']).each_with_index do |cp, idx|
          next unless cp.is_a?(Array) && cp.size >= 3
          px, py, pz = cp[0].to_f, cp[1].to_f, cp[2].to_f
          max_z = cp[3] ? cp[3].to_f : nil
          hit = m.raytest([Geom::Point3d.new(mm(px), mm(py), mm(pz)), Geom::Vector3d.new(0, 0, -1)], true)
          hz = hit ? to_mm(hit[0].z) : nil
          hp = hit ? hit[1].map { |e| e.respond_to?(:name) ? utf8(e.name) : '' }.reject(&:empty?) : []
          ok = max_z.nil? ? true : (hz.nil? || hz <= max_z)
          custom_probes << { 'probe' => idx + 1, 'at_mm' => [px, py, pz], 'hit_z_mm' => hz, 'hit_path' => hp, 'ok' => ok }
          unless ok
            issues << {
              'severity' => 'error',
              'code' => 'CUTOUT_BLOCKED',
              'message' => "Cutout probe ##{idx + 1} at [#{px}, #{py}] hit '#{hp.join('/')}' at z=#{hz} mm (expected <= #{max_z} mm).",
              'fix_hint' => "Split the blocking slab around this void/opening so it remains clear down to <= #{max_z} mm."
            }
          end
        end
        checks['custom_cutout_probes'] = custom_probes unless custom_probes.empty?

        errors = issues.count { |i| i['severity'] == 'error' }
        warnings = issues.count { |i| i['severity'] == 'warning' }
        score = [100 - errors * 20 - warnings * 5, 0].max
        reasoning = [
          "Top-level hygiene: #{checks['top_level_groups']} group(s), #{dups.size} duplicate name(s).",
          "Stairwell cutouts: #{stair_checks.size} vertical ray probe(s), #{stair_checks.count { |c| c['blocked_by_slab'] }} blocked by slab.",
          "Stair vs wall clashes: #{overlap_hits.size} overlap(s) detected.",
          "Wall vs door/window clashes: #{opening_hits.size} perpendicular intersection(s) detected.",
          "Doorway/passage clearances (>= #{min_clear_mm.round} mm): #{door_checks.size} ray probe(s), #{door_checks.count { |d| !d['ok'] }} tight passage(s).",
          "Furniture lints: #{furn_leaves.size} item(s) checked, #{floater_hits.size} floating, #{furn_overlaps.size} 3D overlap(s), #{light_leaves.size}/#{light_cap} ceiling fixtures." +
            (must_results.empty? ? '' : " Retained items: #{must_results.count { |r| r['present'] }}/#{must_results.size} present.")
        ]
        {
          'score' => score,
          'status' => errors == 0 ? (warnings == 0 ? 'pass' : 'pass_with_warnings') : 'fail',
          'error_count' => errors,
          'warning_count' => warnings,
          'reasoning' => reasoning,
          'issues' => issues,
          'checks' => checks,
        }
      end

      # ------------------------------------------------------------------
      # Group F: Local .skp Asset Library & Smart Placeholder Swapper
      # ------------------------------------------------------------------
      def self.list_local_assets(p)
        dir = (p['dir'] || ENV['SKETCHUP_ASSETS_DIR'] || 'D:/SketchUpAssets').to_s
        raise ArgumentError, "Asset folder not found: #{dir}" unless File.directory?(dir)
        query = p['query'].to_s.strip
        rx = query.empty? ? nil : Regexp.new(Regexp.escape(query), Regexp::IGNORECASE)
        limit = (p['limit'] || 200).to_i.clamp(1, 1000)

        root_norm = File.expand_path(dir).tr('\\', '/')
        assets = []
        Dir.glob(File.join(root_norm, '**', '*.skp'), File::FNM_CASEFOLD).sort.each do |fp|
          rel = fp.sub(%r{\A#{Regexp.escape(root_norm)}/?}, '')
          next if rx && !(rel =~ rx)
          parts = rel.split('/')
          category = parts.size > 1 ? parts[0] : 'General'
          assets << {
            'name' => utf8(File.basename(fp, '.*')),
            'category' => utf8(category),
            'relative_path' => utf8(rel),
            'path' => utf8(fp),
            'size_kb' => (File.size(fp) / 1024.0).round(1),
          }
          break if assets.size >= limit
        end
        {
          'dir' => utf8(root_norm),
          'count' => assets.size,
          'assets' => assets,
        }
      end

      def self.find_group_or_comp_by_name(ents, target_name)
        ents.each do |e|
          next unless e.is_a?(Sketchup::Group) || e.is_a?(Sketchup::ComponentInstance)
          return e if utf8(e.name).casecmp?(target_name)
          if e.is_a?(Sketchup::Group)
            found = find_group_or_comp_by_name(e.entities, target_name)
            return found if found
          end
        end
        nil
      end

      def self.replace_with_skp(p)
        skp_path = File.expand_path(p['path'].to_s)
        raise ArgumentError, "SKP file not found: #{skp_path}" unless File.exist?(skp_path) && File.extname(skp_path).casecmp?('.skp')

        target = if p['id']
                   find_by_any_id(p['id'], p['id_type'] || 'auto')
                 elsif p['name'] && !p['name'].to_s.empty?
                   find_group_or_comp_by_name(model.entities, p['name'].to_s)
                 end
        raise ArgumentError, "Target placeholder not found (id=#{p['id']}, name=#{p['name']})" unless target && (target.is_a?(Sketchup::Group) || target.is_a?(Sketchup::ComponentInstance))

        with_op('replace_with_skp') do |m|
          old_bb = target.bounds
          raise ArgumentError, 'Target placeholder has empty bounds' if old_bb.empty?
          old_cx = (old_bb.min.x + old_bb.max.x) * 0.5
          old_cy = (old_bb.min.y + old_bb.max.y) * 0.5
          old_min_z = old_bb.min.z
          old_w = old_bb.width
          old_d = old_bb.height
          old_h = old_bb.depth
          old_layer = target.layer
          old_name = utf8(target.name)
          parent_ents = target.parent.respond_to?(:entities) ? target.parent.entities : m.active_entities

          defn = m.definitions.load(skp_path)
          raise "Failed to load SKP definition from #{skp_path}" unless defn

          inst = parent_ents.add_instance(defn, Geom::Transformation.new)
          inst.name = (p['new_name'] && !p['new_name'].to_s.empty?) ? p['new_name'].to_s : old_name
          inst.layer = p['tag'] ? KhuongDoan::SuMcp.get_tag(p['tag'], p['tag_style']) : old_layer

          rot_deg = p['rotation_deg'].to_f
          if rot_deg != 0.0
            inst.transform!(Geom::Transformation.rotation(inst.bounds.center, Z_AXIS, rot_deg.degrees))
          end

          # Scale mode: none | fit_aspect (default) | fit_stretch | width | height
          mode = (p['scale_mode'] || 'fit_aspect').to_s
          nb = inst.bounds
          scale_applied = [1.0, 1.0, 1.0]
          unless mode == 'none' || nb.empty? || nb.width <= 0 || nb.height <= 0 || nb.depth <= 0
            sx = old_w / nb.width
            sy = old_d / nb.height
            sz = old_h / nb.depth
            case mode
            when 'fit_stretch'
              scale_applied = [sx, sy, sz]
            when 'width'
              s = [sx, sy].max
              scale_applied = [s, s, s]
            when 'height'
              scale_applied = [sz, sz, sz]
            else # fit_aspect: uniform scale fitting cleanly inside placeholder box
              s = [sx, sy, sz].min
              scale_applied = [s, s, s]
            end
            inst.transform!(Geom::Transformation.scaling(nb.min, *scale_applied))
          end

          # Snap centered XY and flush bottom Z onto exact placeholder seat!
          nb2 = inst.bounds
          new_cx = (nb2.min.x + nb2.max.x) * 0.5
          new_cy = (nb2.min.y + nb2.max.y) * 0.5
          dx = old_cx - new_cx
          dy = old_cy - new_cy
          dz = old_min_z - nb2.min.z
          inst.transform!(Geom::Transformation.translation(Geom::Vector3d.new(dx, dy, dz)))

          target.erase! if p['delete_placeholder'] != false
          res = KhuongDoan::SuMcp.entity_summary(inst)
          res['replaced_name'] = old_name
          res['skp_path'] = utf8(skp_path)
          res['scale_mode'] = mode
          res['scale_applied'] = scale_applied.map { |v| v.round(4) }
          res
        end
      end
    end
  end
end

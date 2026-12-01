module Legacy
  module Conceptio
    # Phase 7b — `design/planting_plan` → `Concept` (racine de l'outil plan ;
    # D15 : la scène Concept a absorbé le recordable Plan).
    #
    # Même logique que PaletteImporter : le Concept EST la racine de l'outil
    # `plan` du projet (un par projet, index unique legacy) — on LIE la
    # LegacyRef à la racine existante au lieu de composer un doublon.
    #
    # NON MAPPÉES (rapport de PR) : image_url (le FOND DE PLAN est un binaire —
    # hors périmètre C1, archive storage manquante ; l'URL reste re-dérivable du
    # snapshot via LegacyRef pour le rapatriement `has_one_attached :background`),
    # layout.
    #
    # T9 (ISC-508) — `scale_data` → calibration : le calage prototype
    # `{point1:{x,y}, point2:{x,y}, realWorldCm}` (fractions 0..1, distance en cm)
    # est EXACTEMENT le contrat de `Concept.calibration_attributes` (2 points +
    # distance en m). Enrich only : une scène déjà calée dans la prod vivante
    # n'est jamais réécrite ; un scale_data dégénéré (distance nulle, points
    # confondus) est ignoré — la scène reste non calée, l'alerte Échelle la porte.
    class PlanImporter < BaseImporter
      def legacy_table = "design_planting_plans"
      def target_class = Concept

      private

      def attributes(row)
        calibration_attributes(row[:scale_data]) || {}
      end

      def calibration_attributes(raw)
        data = raw.is_a?(String) ? JSON.parse(raw) : raw
        return nil unless data.is_a?(Hash)
        data = data.deep_stringify_keys
        p1, p2 = data["point1"], data["point2"]
        return nil unless p1.is_a?(Hash) && p2.is_a?(Hash)
        Concept.calibration_attributes(
          ax: p1["x"].to_f, ay: p1["y"].to_f, bx: p2["x"].to_f, by: p2["y"].to_f,
          distance_m: data["realWorldCm"].to_f / 100
        )
      rescue JSON::ParserError
        nil
      end

      # La racine plan est DÉJÀ persistée (install_tool!) : le `save!` générique
      # d'import_row ne rejouera pas les attrs — le calage s'applique ici, et
      # seulement si la scène n'est pas déjà calée (prod vivante fait foi).
      def build_record(attrs, row)
        project = resolve_project(row, row[:project_id])
        return nil unless project

        root = tool_root(project, "plan") ||
               project.install_tool!(kind: "plan", creator: creator).root_recording
        concept = root.recordable
        calibration = attrs.slice(:width_m, :height_m, :calibration)
        concept.update!(calibration) if calibration.present? && !concept.calibrated?
        concept
      end
    end
  end
end

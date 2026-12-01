module Legacy
  module Structurel
    # Structurel — `pole_project` → `Project` (kind: circle, rattaché à son Pole).
    #
    # Un pole_project legacy = porteur générique de tâches/heures. Aucun kind
    # cible « générique » n'existe (KINDS = design/academy/circle/hq) : `circle`
    # est le kind NEUTRE de l'app (défaut de ProjectsController#new) — design et
    # academy déclencheraient les lentilles Conceptio/Academio (palettes,
    # tarifs…) que ces projets n'ont pas ; hq est le singleton du hub.
    #
    # Colonnes legacy consommées :
    #   name                → Project.name
    #   description + notes → Project.description
    #   pole (chaîne libre) → Project.pole via Pole::CANONICAL_KEYS du hub :
    #                         « academy » → academy, « design » → design_lab ;
    #                         NULL (28/31) ou pôle absent du hub → non posé
    #   status (FR) → Project.status (mapping lossy documenté : Terminé → archived,
    #                 No go → archived (décision close = hors grille active) ;
    #                 En attente/En cours/Idée/Standby → active)
    #   created_at / updated_at → posés à la création (fidélité M2, socle)
    #
    # NON MAPPÉES (rapport de PR) : la granularité du statut legacy (Idée /
    # En attente / En cours / Standby, re-dérivable du snapshot),
    # needs_reclassification (drapeau de tri Notion), notion_* (artefacts
    # d'import, panier Phase 11).
    #
    # `time_tracking_enabled: true` à la création : 68 heures racine legacy sont
    # portées par des PoleProject (visibles dans le Reporting du projet).
    class PoleProjectImporter < BaseImporter
      TOOLS = %w[message_board todoset vault schedule reporting].freeze
      POLE_KEYS = { "academy" => "academy", "design" => "design_lab" }.freeze
      STATUS_MAP = { "Terminé" => "archived", "No go" => "archived" }.freeze

      def legacy_table = "pole_projects"
      def target_class = Project

      private

      def attributes(row)
        { name: row[:name].presence, description: description(row) }.compact
      end

      def create_only_attributes(row)
        { hub: hub, creator: creator, kind: "circle",
          status: STATUS_MAP.fetch(row[:status].to_s, "active"),
          time_tracking_enabled: true,
          pole: hub.poles.find_by(canonical_key: POLE_KEYS[row[:pole].to_s]) }.compact
      end

      def after_import_row(project, _row, _ref)
        TOOLS.each do |kind|
          project.install_tool!(kind: kind, creator: creator) unless project.tools.exists?(kind: kind)
        end
      end

      def description(row)
        parts = [ row[:description], row[:notes] ].map { |v| v.to_s.strip }.reject(&:blank?)
        parts.map { |v| Legacy::Importer.rich_body(v) }.join.presence
      end
    end
  end
end

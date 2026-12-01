module Legacy
  module Conceptio
    # Phase 7b — `design/project` → `Project` (kind: design).
    #
    # Un projet de design de l'ancienne app = un projet-bucket dans le hub cible
    # (comme Academy::TrainingImporter pour kind: academy). C'est la RACINE de la
    # chaîne Conceptio : palettes, plans, documents, réunions, équipe et heures
    # s'y rattachent toutes (chaînage via LegacyRef).
    #
    # Colonnes legacy consommées :
    #   design_projects.name              → Project.name
    #   design_projects.notes             → Project.description
    #   design_projects.start_date        → Project.starts_on
    #   design_projects.google_photos_url → Project.photo_album_url
    #   design_projects.phase             → Project.design_phase (T9 ISC-508, D1 :
    #     mapping 1:1 des 7 valeurs legacy, SAUF co-gestion → completed (D1bis — le
    #     suivi post-plantation vit dans le module Suivi, pas dans une 7e phase) ;
    #     inconnu/vide → reception (défaut modèle). Posée à la CRÉATION seulement :
    #     aucun gabarit de to-dos appliqué (D3 vaut à l'ENTRÉE de phase dans la prod
    #     vivante — un import n'est pas une entrée de phase) ni PhaseTransition
    #     (l'historique legacy des transitions n'existe pas).
    #   design_projects.area              → Project.design_area_m2 (si > 0)
    #   design_projects.project_type      → Project.design_project_type (D1, axe conservé)
    #   design_projects.kind              → Project.design_kind (client/interne — D1)
    #   design_projects.status            → Project.status (mapping lossy documenté :
    #     archived → archived ; completed → archived (projet terminé = hors grille
    #     active, sémantique Basecamp) ; pending/active → active)
    #   created_at / updated_at           → posés à la création (fidélité M2, base)
    #
    # NON MAPPÉES (aucun champ cible sur Project — listées au rapport de PR) :
    #   adresse/géo (city, street, postcode, country_name, place_id, latitude,
    #   longitude), pipeline design (number, format_code),
    #   client dénormalisé (client_id, client_name, client_email, client_phone,
    #   client_interests, acquisition_channel, client_portal_token) — « pas de
    #   clients dans Terranova » (invariant), lien re-dérivable via LegacyRef ;
    #   finances/heures agrégées (expenses_*, hours_*, designer_rate,
    #   retrocession_rate) — couche reporting/Administratio ; planting_date,
    #   website_url, closed_at, closure_feedback, project_manager_id (l'équipe
    #   réelle passe par design_team_members), tally_submission_id, notion_*,
    #   template_id (⛔ templates 0 ligne).
    #
    # `time_tracking_enabled: true` à la création : les 711 heures legacy
    # (design_project_timesheets) doivent être visibles dans le Reporting du projet.
    class ProjectImporter < Legacy::Importer
      # Outils du projet design accueillant la chaîne : palette végétale, plan,
      # Docs & Files (documents), calendrier (réunions), reporting (heures).
      TOOLS = %w[palette plan vault schedule reporting].freeze

      # Statuts legacy → cycle de vie du bucket. Défaut : active.
      STATUS_MAP = { "archived" => "archived", "completed" => "archived" }.freeze

      # T9 (D1/D1bis) — les 7 phases legacy → les 6 DESIGN_PHASES. `termine` ET
      # `co-gestion` convergent sur completed ; tout le reste est un renommage.
      PHASE_MAP = {
        "reception" => "reception", "offre" => "offer", "pre-projet" => "pre_design",
        "projet-detaille" => "detailed_design", "mise-en-oeuvre" => "implementation",
        "co-gestion" => "completed", "termine" => "completed"
      }.freeze

      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      def legacy_table = "design_projects"
      def target_class = Project

      private

      attr_reader :hub, :creator

      # Enrichissables au rejeu (la prod vivante fait foi ; seuls les champs restés
      # vides sont remplis).
      def attributes(row)
        {
          name: row[:name].presence,
          description: Legacy::Importer.rich_body(row[:notes].presence),
          starts_on: row[:start_date].presence,
          photo_album_url: row[:google_photos_url].presence,
          design_area_m2: (row[:area] if row[:area].to_f.positive?),
          design_project_type: row[:project_type].presence,
          design_kind: row[:kind].presence
        }.compact
      end

      # Posés à la SEULE création : jamais réécrits par enrich (le statut vit
      # ensuite sa vie dans la prod vivante).
      def create_only_attributes(row)
        {
          hub: hub, creator: creator, kind: "design",
          status: STATUS_MAP.fetch(row[:status].to_s, "active"),
          design_phase: PHASE_MAP.fetch(row[:phase].to_s, "reception"),
          time_tracking_enabled: true
        }
      end

      # Après création/rejeu du projet-bucket, installe ses outils via le hook
      # post-save. Idempotent : le guard `tools.exists?` évite tout doublon au rejeu.
      def after_import_row(project, _row, _ref)
        TOOLS.each do |kind|
          project.install_tool!(kind: kind, creator: creator) unless project.tools.exists?(kind: kind)
        end
      end
    end
  end
end

module Legacy
  module Structurel
    # Étape structurel — base commune des sous-importeurs du lot D (« structurel
    # + photos »), calquée sur Conceptio::BaseImporter, PLUS la résolution des
    # PORTEURS POLYMORPHES du legacy : task_lists, project_memberships, events,
    # posts, albums et timesheets pointent un porteur `*_type` / `*_id` parmi
    # Guild / PoleProject / Academy::Training / Design::Project — tous déjà des
    # `Project` côté cible (créés ici pour les deux premiers, par les phases
    # 6b/7b pour les deux autres), chaînés via LegacyRef.
    #
    # Invariants hérités de Legacy::Importer : idempotence (find-by-LegacyRef),
    # enrich (ne remplit que les champs vides), resolve!/unresolved! (healing au
    # rejeu), Report par table, skip-and-log par ligne.
    class BaseImporter < Legacy::Importer
      # porteur legacy → table legacy dont le LegacyRef pointe le Project cible.
      PORTEUR_TABLES = {
        "Guild"             => "guilds",
        "PoleProject"       => "pole_projects",
        "Academy::Training" => "academy_trainings",
        "Design::Project"   => "design_projects"
      }.freeze

      def initialize(hub:, creator:)
        @hub = hub
        @creator = creator
        super()
      end

      private

      attr_reader :hub, :creator

      # Porteur polymorphe → Project via LegacyRef. Type inconnu → non résolu
      # (loggé sous le nom du type, arbitrable en réconciliation) ; porteur pas
      # encore importé → LegacyUnresolvedRef + création différée (healing).
      def resolve_porteur(row, type:, id:, fk_column:)
        table = PORTEUR_TABLES[type.to_s]
        unless table
          unresolved!(row, fk_column: fk_column, target_table: type.to_s, target_legacy_id: id)
          return nil
        end
        resolve!(row, fk_column: fk_column, legacy_table: table, legacy_id: id)
      end

      # Projet HQ du hub — destination des contenus legacy SANS porteur (events,
      # albums, idea_lists, actions et heures orphelins). L'orchestrateur le
      # garantit (hub.ensure_hq!) ; absent → KeyError, rescapée par le socle
      # (ligne skippée + loggée, jamais de crash de run).
      def hq
        @hq ||= hub.hq_project || raise(KeyError, "HQ manquant — lancer hub.ensure_hq! avant l'import")
      end

      # Outil d'un projet, installé au besoin (idempotent). Les projets des
      # phases 6b/7b n'ont pas tous les outils que le structurel peuple (ex.
      # todoset sur un projet academy) : l'installation est additive.
      def ensure_tool!(project, kind)
        project.tools.find_by(kind: kind) || project.install_tool!(kind: kind, creator: creator)
      end

      def tool_root!(project, kind) = ensure_tool!(project, kind).root_recording
    end
  end
end

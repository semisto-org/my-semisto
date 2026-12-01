module Legacy
  # Étape structurel (lot D « structurel + photos », arbitrage 2026-07-02 i) —
  # importe la couche collaboration de l'ancienne app vers Terranova-2026, en
  # étrangleur idempotent. Orchestre les sous-importeurs Legacy::Structurel::*
  # dans l'ORDRE DE DÉPENDANCE — chaînage FK exclusivement via LegacyRef :
  #
  #    1. guild              → Project (kind: circle)      ← racine (ISA L.612)
  #    2. guild_document     → Document (vault du cercle)  ← besoin du cercle
  #    3. pole_project       → Project (kind: circle+pole) ← racine
  #    4. project_membership → ProjectMembership           ← besoin des projets (4 porteurs)
  #    5. task_list          → Todolist                    ← besoin des projets
  #    6. task               → Todo (+ assignations)       ← besoin des listes
  #    7. action             → Todo (multi-porteurs)       ← besoin listes + projets + HQ
  #    8. event              → ScheduleEntry (HQ)          ← besoin du HQ
  #    9. post               → Message (message_board)     ← besoin du projet porteur
  #   10. album              → dossier Vault (Docs & Files)← besoin projets + HQ
  #   11. album_media_item   → Document (dans le dossier)  ← besoin de l'album
  #   12. idea_list          → Todolist (todoset HQ)       ← besoin du HQ
  #   13. idea_item          → Todo                        ← besoin de la liste
  #   14. timesheet (racine) → Timesheet                   ← besoin projets + HQ + members
  #
  # PRÉALABLES (run réel) : identité (members→Member/User), Academy (6b) et
  # Conceptio (7b) importés avant — les porteurs Academy::Training et
  # Design::Project résolvent via leurs LegacyRef ; sinon LegacyUnresolvedRef +
  # healing au rejeu. Le HQ du hub est garanti ici (ensure_hq!) avec ses outils
  # d'accueil (todoset/schedule/vault) et le suivi du temps (254 heures racine
  # sans projet y sont composées).
  #
  # HORS PÉRIMÈTRE (rien à coder ici, cf. LegacyDisposition) :
  # notion_records/assets + notes racine (Phase 11, décision 11.1) ; flux
  # dérivés/régénérés (subscriptions 7, notifications 3, activity_events 6) et
  # tables à 0 ligne (chat_messages, comments, reactions, mentions, post_its,
  # hill_chart_snapshots, event_attendees, event_action_items) ; Shape-Up
  # (3 cycle_periods, archive à coût nul) — comptés par l'extracteur
  # (#unmaterialized). Knowledge et Stratégie ont leurs propres orchestrateurs
  # (KnowledgeImporter, StrategyArchiveImporter).
  #
  # FORME DES LIGNES (extraction : Legacy::StructurelExtractor — synthétique en
  # test) : chaque collection est un tableau de Hash mimant une ligne legacy
  # (clé `:id` = PK legacy). Un run cible un unique hub (mono-lab).
  class StructurelImporter
    attr_reader :hub, :creator, :member_overrides, :member_email_overrides,
                :guild_importer, :guild_document_importer, :pole_project_importer,
                :membership_importer, :task_list_importer, :task_importer,
                :action_importer, :event_importer, :post_importer,
                :album_importer, :album_media_item_importer,
                :idea_list_importer, :idea_item_importer, :timesheet_importer

    # Outils d'accueil du HQ : événements collectifs (schedule), brainstorms et
    # actions orphelines (todoset), albums sans porteur (vault).
    HQ_TOOLS = %w[todoset schedule vault].freeze

    # `member_email_overrides` : MEMBER-MAP validé (slug → email) arbitrant les
    # `actions.assignee_name` ambigus. Lu PAR DÉFAUT depuis
    # Reference/StructurelMemberMap.yml (env `STRUCTUREL_MEMBER_MAP` surchargeable ;
    # fichier absent → map vide → assignation par nom inchangée).
    def initialize(hub:, creator:, member_overrides: {}, member_email_overrides: Structurel::MemberMap.load)
      @hub = hub
      @creator = creator
      @member_overrides = member_overrides
      @member_email_overrides = member_email_overrides
    end

    def run(guilds: [], guild_documents: [], pole_projects: [], project_memberships: [],
            task_lists: [], tasks: [], actions: [], events: [], posts: [],
            albums: [], album_media_items: [], idea_lists: [], idea_items: [],
            timesheets: [])
      prepare_hq!

      @guild_importer            = Structurel::GuildImporter.new(hub: hub, creator: creator).tap { |i| i.run(guilds) }
      @guild_document_importer   = Structurel::GuildDocumentImporter.new(hub: hub, creator: creator).tap { |i| i.run(guild_documents) }
      @pole_project_importer     = Structurel::PoleProjectImporter.new(hub: hub, creator: creator).tap { |i| i.run(pole_projects) }
      @membership_importer       = Structurel::ProjectMembershipImporter.new(hub: hub, creator: creator).tap { |i| i.run(project_memberships) }
      @task_list_importer        = Structurel::TaskListImporter.new(hub: hub, creator: creator).tap { |i| i.run(task_lists) }
      @task_importer             = Structurel::TaskImporter.new(hub: hub, creator: creator).tap { |i| i.run(tasks) }
      @action_importer           = Structurel::ActionImporter.new(hub: hub, creator: creator, member_overrides: member_overrides, member_email_overrides: member_email_overrides).tap { |i| i.run(actions) }
      @event_importer            = Structurel::EventImporter.new(hub: hub, creator: creator).tap { |i| i.run(events) }
      @post_importer             = Structurel::PostImporter.new(hub: hub, creator: creator).tap { |i| i.run(posts) }
      @album_importer            = Structurel::AlbumImporter.new(hub: hub, creator: creator).tap { |i| i.run(albums) }
      @album_media_item_importer = Structurel::AlbumMediaItemImporter.new(hub: hub, creator: creator).tap { |i| i.run(album_media_items) }
      @idea_list_importer        = Structurel::IdeaListImporter.new(hub: hub, creator: creator).tap { |i| i.run(idea_lists) }
      @idea_item_importer        = Structurel::IdeaItemImporter.new(hub: hub, creator: creator).tap { |i| i.run(idea_items) }
      @timesheet_importer        = Structurel::TimesheetImporter.new(hub: hub, creator: creator, member_overrides: member_overrides, member_email_overrides: member_email_overrides).tap { |i| i.run(timesheets) }

      Rails.logger.info("[Legacy::StructurelImporter] #{summary}")
      summary
    end

    def summary
      {
        guilds:              guild_importer&.report&.to_h,
        guild_documents:     guild_document_importer&.report&.to_h,
        pole_projects:       pole_project_importer&.report&.to_h,
        project_memberships: membership_importer&.report&.to_h,
        task_lists:          task_list_importer&.report&.to_h,
        tasks:               task_importer&.report&.to_h,
        actions:             action_importer&.report&.to_h&.merge(mirrored_tasks: action_importer.mirrored_tasks),
        events:              event_importer&.report&.to_h,
        posts:               post_importer&.report&.to_h,
        albums:              album_importer&.report&.to_h,
        album_media_items:   album_media_item_importer&.report&.to_h,
        idea_lists:          idea_list_importer&.report&.to_h,
        idea_items:          idea_item_importer&.report&.to_h,
        timesheets:          timesheet_importer&.report&.to_h
      }
    end

    private

    # HQ + outils d'accueil, idempotent. Le suivi du temps y est activé (les
    # heures orphelines de projet y sont composées, visibles au Reporting).
    def prepare_hq!
      hq = hub.ensure_hq!(creator)
      HQ_TOOLS.each do |kind|
        hq.install_tool!(kind: kind, creator: creator) unless hq.tools.exists?(kind: kind)
      end
      hq.update!(time_tracking_enabled: true) unless hq.time_tracking_enabled?
      hq
    end
  end
end

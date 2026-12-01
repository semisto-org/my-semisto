module Legacy
  # Phase 7b — importe la chaîne Design (Conceptio) de l'ancienne app
  # (`~/code/terranova`, tables `design_*`) vers Terranova-2026, en étrangleur
  # idempotent. Orchestre neuf sous-importeurs (Legacy::Conceptio::*) dans
  # l'ORDRE DE DÉPENDANCE — le chaînage FK se fait exclusivement via LegacyRef :
  #
  #   1. project         → Project (kind: design)      ← racine (bucket + outils)
  #   2. project_palette → Palette (racine outil)      ← besoin du projet
  #   3. palette_item    → PaletteItem (recordable)    ← besoin de la palette (+ Planto)
  #   4. planting_plan   → Plan (racine outil)         ← besoin du projet
  #   5. plant_marker    → PlantMarker (recordable)    ← besoin du plan (+ items)
  #   6. project_document→ Document (Docs & Files)     ← besoin du projet (vault)
  #   7. project_meeting → ScheduleEntry               ← besoin du projet (schedule)
  #   8. team_member     → ProjectMembership           ← besoin projet + Member→User
  #   9. project_timesheet → Timesheet (recordable)    ← besoin projet + User
  #  10. annotation      → Comment sur le Document     ← besoin du document (T9 ISC-508)
  #  11. site_analysis   → SiteAnalysis (recordable)    ← besoin du projet (V1.x T2)
  #  12. methodology_item→ MethodologyItem (recordable) ← besoin du projet
  #  13. analysis_section→ données du nœud de trame     ← besoin des nœuds (11 → 12)
  #  14. interview       → Interview (recordable)       ← besoin du projet
  #  15. observation_note→ ObservationNote (recordable) ← besoin du projet
  #  16. soil_sample     → SoilSample (recordable)      ← besoin du projet
  #  17. quote           → Quote (recordable)           ← besoin du projet (V1.x T3, D7)
  #  18. quote_line      → QuoteLine (enfant du devis)  ← besoin du devis
  #  19. project_client  → ProjectHolder (porteur)      ← besoin projet + contact (V1.x T4, D8)
  #  20. client_contribution → réponses dans l'analyse  ← besoin du projet
  #  21. plant_record    → PlantRecord (suivi)         ← besoin projet + marqueur/item (V1.x T9)
  #  22. intervention    → Intervention                ← besoin du plant_record
  #  23. follow_up_visit → FollowUpVisit               ← besoin du projet
  #
  # HORS PÉRIMÈTRE (rien à coder ici, cf. LegacyDisposition § Design) :
  # design_calendars (70) → recalculé depuis la palette ;
  # design_client_contributions (35) → page My Semisto du porteur (D8, V1.x T4) ;
  # template_id (templates 0 ligne) ;
  # (design_project_clients A une cible depuis V1.x T4 : le porteur, D8.)
  #
  # FORME DES LIGNES (extraction : Legacy::ConceptioExtractor — synthétique en
  # test) : chaque collection est un tableau de Hash mimant une ligne legacy
  # (clé `:id` = PK legacy). Un run cible un unique hub (mono-lab).
  #
  #   Legacy::ConceptioImporter.new(hub: hub, creator: user).run(
  #     projects:, palettes:, palette_items:, plans:, markers:,
  #     documents:, meetings:, team_members:, timesheets:
  #   )
  #
  # INVARIANTS hérités de Legacy::Importer (par sous-importeur) : idempotence
  # (rejeu×2 = 0 doublon), enrich (ne remplit que les champs vides), FK cross-
  # domaine via LegacyRef + LegacyUnresolvedRef (healing au rejeu), Report par
  # table. Écriture via la spine (Recording.compose!) pour les recordables.
  class ConceptioImporter
    attr_reader :hub, :creator, :member_overrides, :member_email_overrides,
                :project_importer, :palette_importer, :palette_item_importer,
                :plan_importer, :marker_importer, :document_importer,
                :meeting_importer, :team_member_importer, :timesheet_importer,
                :annotation_importer, :site_analysis_importer, :methodology_item_importer,
                :analysis_section_importer, :interview_importer, :observation_note_importer,
                :soil_sample_importer, :quote_importer, :quote_line_importer,
                :project_client_importer, :client_contribution_importer,
                :plant_record_importer, :intervention_importer, :follow_up_visit_importer

    # `member_email_overrides` : MEMBER-MAP validé (slug/UUID → email), lu par
    # défaut depuis Reference/StructurelMemberMap.yml — les heures Conceptio et
    # structurelles portent les MÊMES identifiants Notion, elles méritent le même
    # arbitrage. Fichier absent → map vide → comportement inchangé.
    def initialize(hub:, creator:, member_overrides: {}, member_email_overrides: Structurel::MemberMap.load)
      @hub = hub
      @creator = creator
      @member_overrides = member_overrides
      @member_email_overrides = member_email_overrides
    end

    # Exécute la chaîne dans l'ordre de dépendance. Chaque sous-importeur est
    # rejouable indépendamment ; l'orchestrateur ne fait qu'ordonner. Retourne le
    # récap agrégé (Report par table) ; les instances restent accessibles pour
    # les tallies fins (orphelins, non résolus).
    def run(projects: [], palettes: [], palette_items: [], plans: [], markers: [],
            documents: [], meetings: [], team_members: [], timesheets: [], annotations: [],
            site_analyses: [], methodology_items: [], analysis_sections: [],
            interviews: [], observation_notes: [], soil_samples: [],
            quotes: [], quote_lines: [], project_clients: [], client_contributions: [],
            plant_records: [], interventions: [], follow_up_visits: [])
      @project_importer      = Conceptio::ProjectImporter.new(hub: hub, creator: creator).tap { |i| i.run(projects) }
      @palette_importer      = Conceptio::PaletteImporter.new(hub: hub, creator: creator).tap { |i| i.run(palettes) }
      @palette_item_importer = Conceptio::PaletteItemImporter.new(hub: hub, creator: creator).tap { |i| i.run(palette_items) }
      @plan_importer         = Conceptio::PlanImporter.new(hub: hub, creator: creator).tap { |i| i.run(plans) }
      # Les marqueurs pointent plan ET items → joués après les deux.
      @marker_importer       = Conceptio::PlantMarkerImporter.new(hub: hub, creator: creator).tap { |i| i.run(markers) }
      @document_importer     = Conceptio::ProjectDocumentImporter.new(hub: hub, creator: creator).tap { |i| i.run(documents) }
      @meeting_importer      = Conceptio::ProjectMeetingImporter.new(hub: hub, creator: creator).tap { |i| i.run(meetings) }
      @team_member_importer  = Conceptio::TeamMemberImporter.new(hub: hub, creator: creator).tap { |i| i.run(team_members) }
      @timesheet_importer    = Conceptio::TimesheetImporter.new(hub: hub, creator: creator, member_overrides: member_overrides, member_email_overrides: member_email_overrides).tap { |i| i.run(timesheets) }
      # Les annotations pointent les documents → jouées après eux (T9 ISC-508).
      @annotation_importer   = Conceptio::AnnotationImporter.new(hub: hub, creator: creator).tap { |i| i.run(annotations) }
      # V1.x T2 (ISC-517) — l'amont. Les données d'analyse (13) passent APRÈS les
      # nœuds de méthodologie (12) : elles enrichissent le nœud plutôt que d'en
      # poser un second, que la spine refuserait.
      @site_analysis_importer    = Conceptio::SiteAnalysisImporter.new(hub: hub, creator: creator).tap { |i| i.run(site_analyses) }
      @methodology_item_importer = Conceptio::MethodologyItemImporter.new(hub: hub, creator: creator).tap { |i| i.run(methodology_items) }
      @analysis_section_importer = Conceptio::AnalysisSectionImporter.new(hub: hub, creator: creator).tap { |i| i.run(analysis_sections) }
      @interview_importer        = Conceptio::InterviewImporter.new(hub: hub, creator: creator).tap { |i| i.run(interviews) }
      @observation_note_importer = Conceptio::ObservationNoteImporter.new(hub: hub, creator: creator).tap { |i| i.run(observation_notes) }
      @soil_sample_importer      = Conceptio::SoilSampleImporter.new(hub: hub, creator: creator).tap { |i| i.run(soil_samples) }
      # T3 (D7) — les devis, puis leurs lignes (qui les pointent).
      @quote_importer            = Conceptio::QuoteImporter.new(hub: hub, creator: creator).tap { |i| i.run(quotes) }
      @quote_line_importer       = Conceptio::QuoteLineImporter.new(hub: hub, creator: creator).tap { |i| i.run(quote_lines) }
      # T4 (D8) — le porteur, puis ce qu'il a écrit (qui rejoint l'analyse).
      @project_client_importer      = Conceptio::ProjectClientImporter.new(hub: hub, creator: creator).tap { |i| i.run(project_clients) }
      @client_contribution_importer = Conceptio::ClientContributionImporter.new(hub: hub, creator: creator).tap { |i| i.run(client_contributions) }
      # T9 — le suivi de vie ; les interventions pointent les plants, donc après eux.
      @plant_record_importer     = Conceptio::PlantRecordImporter.new(hub: hub, creator: creator).tap { |i| i.run(plant_records) }
      @intervention_importer     = Conceptio::InterventionImporter.new(hub: hub, creator: creator).tap { |i| i.run(interventions) }
      @follow_up_visit_importer  = Conceptio::FollowUpVisitImporter.new(hub: hub, creator: creator).tap { |i| i.run(follow_up_visits) }

      Rails.logger.info("[Legacy::ConceptioImporter] #{summary}")
      summary
    end

    # Récap agrégé : Report (créés/enrichis/inchangés/non résolus/skippés) par
    # table + orphelins documents (project_id NULL, jamais importés).
    def summary
      {
        projects:      project_importer&.report&.to_h,
        palettes:      palette_importer&.report&.to_h,
        palette_items: palette_item_importer&.report&.to_h,
        plans:         plan_importer&.report&.to_h,
        markers:       marker_importer&.report&.to_h,
        documents:     document_importer&.report&.to_h,
        meetings:      meeting_importer&.report&.to_h,
        team_members:  team_member_importer&.report&.to_h,
        timesheets:    timesheet_importer&.report&.to_h,
        annotations:   annotation_importer&.report&.to_h,
        site_analyses:     site_analysis_importer&.report&.to_h,
        methodology_items: methodology_item_importer&.report&.to_h,
        analysis_sections: analysis_section_importer&.report&.to_h,
        interviews:        interview_importer&.report&.to_h,
        observation_notes: observation_note_importer&.report&.to_h,
        soil_samples:      soil_sample_importer&.report&.to_h,
        quotes:            quote_importer&.report&.to_h,
        quote_lines:       quote_line_importer&.report&.to_h,
        project_clients:       project_client_importer&.report&.to_h,
        client_contributions:  client_contribution_importer&.report&.to_h,
        plant_records:     plant_record_importer&.report&.to_h,
        interventions:     intervention_importer&.report&.to_h,
        follow_up_visits:  follow_up_visit_importer&.report&.to_h,
        document_orphans: document_importer&.orphans,
        # M6 — les nœuds de trame dépréciés depuis le legacy : comptés, jamais
        # posés en base (ils y seraient invalides).
        unknown_methodology_nodes: (Array(methodology_item_importer&.unknown_nodes) +
                                    Array(analysis_section_importer&.unknown_nodes)).tally
      }
    end
  end
end

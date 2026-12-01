module Projects
  # 7b.4-V1.x T1 (ISC-512→516) — « l'amont » : la page où l'on consigne ce qu'on
  # a observé AVANT de dessiner. Cinq registres sous cinq onglets : l'analyse de
  # site (12 sections), la trame méthodologique Semisto cochable, l'entrevue du
  # porteur, les notes de terrain géolocalisées et les échantillons de sol.
  #
  # La page ne crée aucune vérité propre : tout est recordable du projet design,
  # commentable et visible dans l'activité par héritage de spine.
  #
  # Epic #1014 (ISC-846, Phase 2) — déplacée de `Conceptio::AnalysisController` :
  # elle rend dans le shell PROJECTO, sous-page de l'outil « Conception », et sa
  # garde est l'appartenance au projet (`Projects::DesignBaseController`) et non
  # plus le grant de la lentille. #1052 avait déjà fait tomber le grant sans
  # déplacer la route ; ici la route suit — un designer ne change plus de shell
  # entre l'équipe du projet et l'analyse de son terrain.
  class AnalysisController < DesignBaseController
    TABS = %w[site methodology interview observations soil].freeze

    def show
      # ISC-925 (#1050) — le fil remonte au projet PUIS à la page de l'outil.
      @concept = conception_recording(@design)
      @tab = TABS.include?(params[:tab]) ? params[:tab] : "site"

      case @tab
      when "site"
        @analysis_recording = singleton_recording!(SiteAnalysis)
        @analysis = @analysis_recording.recordable
        @section = SiteAnalysisSections.valid_section?(params[:section]) ? params[:section] : SiteAnalysisSections.keys.first
        # LA SIGNATURE DES RÉPONSES DU PORTEUR. `HolderQuestionnaire` la range
        # depuis le début (« Une réponse porte QUI a répondu et QUAND — sans quoi
        # le designer ne saurait pas d'où sort la phrase qu'il lit ») et la page
        # ne l'a jamais lue : le designer trouvait la parole de son client dans un
        # champ de saisie nu, indiscernable de son propre brouillon, et pouvait
        # l'écraser sans savoir ce qu'il effaçait. My Semisto promet au porteur que
        # « tes réponses arrivent directement chez la personne qui dessine ton
        # jardin » : elles arrivent, mais anonymes.
        @holder_answers = MySemisto::HolderQuestionnaire.new(@analysis) if @section == MySemisto::HolderQuestionnaire::SECTION
      when "methodology"
        @items_by_node = methodology_recordings.index_by { |r| r.recordable.node_key }
        @done_by_step = DesignMethodology.tree.to_h do |step|
          keys = DesignMethodology.leaf_keys_for_step(step[:key])
          [ step[:key], keys.count { |k| @items_by_node[k]&.recordable&.done? } ]
        end
        @open_step = DesignMethodology.tree.map { |s| s[:key] }.include?(params[:step]) ? params[:step] : DesignMethodology.tree.first[:key]
      when "interview"
        @interview_recording = singleton_recording!(Interview)
        @interview = @interview_recording.recordable
      when "observations"
        @notes = recordings_of("ObservationNote").sort_by { |r| r.recordable.captured_on || r.created_at }.reverse
      when "soil"
        @samples = recordings_of("SoilSample").sort_by(&:id)
      end
    end

    private

    # Analyse de site et entrevue : une par projet, créée au besoin (ouvrir la
    # page d'un design qui n'en a pas doit juste marcher — comme la scène T2).
    # La garde d'unicité vit sur la spine ; ici on lit d'abord, on compose après.
    def singleton_recording!(klass)
      type = klass.name
      existing = @design.recordings.active.where(recordable_type: type).order(:id).first
      return existing if existing

      # #1170 (ISC-1071) — UN REGARD NE CRÉE RIEN. Depuis le 2026-09-09, cette
      # page s'ouvre à qui n'est pas membre du chantier (« pas de projet secret »),
      # et à un porteur du grant de coordination depuis #1059. Composer ici ferait
      # naître une analyse de site VIDE dans le projet — et une ligne dans son
      # activité — au seul motif qu'un tiers a regardé. C'est exactement
      # l'écriture que Michael refuse : « aucune action qui crée des données sur
      # le projet ». On rend donc un contenant EN MÉMOIRE : la page affiche des
      # champs vides, et rien n'est écrit. (Les formulaires de la page postent sur
      # le PROJET, `project_site_analysis_path(@design)`, jamais sur l'id de ce
      # recording : un contenant non persisté ne casse aucune URL.)
      recordable = klass.new
      titre = t("conceptio.analysis.#{type.underscore}.title")
      return Recording.new(bucket: @design, creator: Current.user, recordable: recordable, title: titre) unless
        @design.writable_by?(Current.user)

      Recording.compose!(bucket: @design, creator: Current.user, recordable: recordable, title: titre)
    end

    def methodology_recordings
      @design.recordings.active.where(recordable_type: "MethodologyItem").preload(:recordable).to_a
    end

    def recordings_of(type)
      @design.recordings.active.where(recordable_type: type).preload(:recordable).to_a
    end
  end
end

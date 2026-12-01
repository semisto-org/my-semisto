module MySemisto
  # 7b.4-V1.x T4 (ISC-518/519, D8) — « Mon jardin » : la page de SON projet pour
  # le porteur. Il y trouve où en est la conception, qui s'en occupe, ce qui a
  # été partagé, et il y répond aux questionnaires. Aucun accès au hub interne,
  # aucune fuite inter-projets : un design qu'il ne porte pas répond 404.
  class DesignsController < BaseController
    def index
      @designs = accessible.all.to_a
      redirect_to my_semisto_path("/designs/#{@designs.first.id}") if @designs.size == 1
    end

    def show
      @design = accessible.find(params[:id]) or raise ActiveRecord::RecordNotFound
      @phase_label = @design.design_phase_label
      # « Qui s'en occupe » s'adresse au PORTEUR : ce sont des gens. Nova est
      # membre des projets par opt-in (c'est le pont d'IA), et sans ce filtre le
      # client lisait le nom d'un robot dans la liste de celles et ceux qui
      # s'occupent de son jardin, sans un mot d'explication. La fiche interne,
      # elle, continue de la montrer — l'équipe a besoin de savoir qui est là.
      @team = @design.members.where(kind: "human").par_nom.to_a
      @documents = shared_documents(@design)
      @analysis = analysis_for(@design)
      @questionnaire = MySemisto::HolderQuestionnaire.new(@analysis)
      # Vague devis (réponses 1 et 2) — ce qu'on lui propose, et de quoi
      # l'accepter. Un brouillon ne se montre JAMAIS : le porteur ne voit une
      # proposition que lorsque l'équipe l'a envoyée.
      @quotes = visible_quotes(@design)
    end

    # RÉPONSE 2 — « Les deux chemins ouverts » : le porteur accepte depuis sa
    # page. Même écriture que côté équipe (`QuoteAcceptance`) — la recette
    # Administratio se dépose une fois, quel que soit le chemin.
    def accept_quote
      design = accessible.find(params[:id]) or raise ActiveRecord::RecordNotFound
      recording = visible_quotes(design).find { |r| r.id == params[:quote_id].to_i }
      raise ActiveRecord::RecordNotFound unless recording

      unless recording.recordable.accepted?
        recording.recordable.update!(accepted_by_name: current_member.name.presence || current_member.email)
        QuoteAcceptance.call(recording, via: "holder")
      end
      redirect_to my_semisto_path("/designs/#{design.id}"), notice: t("my_semisto.designs.quote_thanks")
    end

    # ISC-519 — le porteur répond ; la réponse atterrit dans l'analyse de site du
    # designer, horodatée et attribuée. Une réponse à la fois (autosave).
    def answer
      design = accessible.find(params[:id]) or raise ActiveRecord::RecordNotFound
      analysis = analysis_for(design, create: true)
      questionnaire = MySemisto::HolderQuestionnaire.new(analysis)
      questionnaire.write(params[:field], params[:value], by: current_member)

      respond_to do |format|
        format.json { render json: { answered_count: questionnaire.answered_count } }
        format.html { redirect_to my_semisto_path("/designs/#{design.id}") }
      end
    end

    private

    def accessible = MySemisto::AccessibleDesigns.for(current_member)

    # Les devis ENVOYÉS ou ACCEPTÉS, version la plus récente d'abord. Un
    # brouillon est un travail en cours de l'équipe : il ne regarde pas le
    # porteur, et le lui montrer serait promettre un prix qui n'est pas arrêté.
    def visible_quotes(design)
      design.recordings.active.where(recordable_type: "Quote").preload(:recordable)
            .select { |r| %w[sent accepted].include?(r.recordable.status) }
            .sort_by { |r| [ -r.recordable.version, -r.id ] }
    end

    # Ce que le porteur voit du coffre : les documents du projet, tels que
    # l'équipe les y a déposés. Rien d'autre du hub ne transite par ici.
    def shared_documents(design)
      design.recordings.active.where(recordable_type: "Document")
            .preload(:recordable, :creator).order(created_at: :desc).limit(20).to_a
    end

    # L'analyse de site du projet : lue si elle existe, créée au premier envoi du
    # porteur (le designer la retrouvera remplie côté Conceptio).
    def analysis_for(design, create: false)
      existing = design.recordings.active.where(recordable_type: "SiteAnalysis").order(:id).first
      return existing&.recordable unless create && existing.nil?
      return existing.recordable if existing

      Recording.compose!(bucket: design, creator: design.creator, recordable: SiteAnalysis.new,
                         title: I18n.t("conceptio.analysis.site_analysis.title")).recordable
    end
  end
end

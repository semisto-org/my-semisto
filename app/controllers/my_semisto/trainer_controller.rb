module MySemisto
  # 2026-10-28 (Michael) — L'ESPACE FORMATEUR de My Semisto, pour le membre qui
  # anime (ou a animé) une activité Academy (`TrainerActivities`).
  #
  #   index → les ressources partagées par l'équipe (`TrainerResources` : modèle
  #           PowerPoint, logos…) et ses activités, à venir puis passées ;
  #   show  → une activité : dates, lieux, participant·es confirmé·es (acompte
  #           reçu, `Academio::SeatCounts`) et le dépôt de documents destinés aux
  #           participant·es — le geste et ses règles restent ceux de la fiche
  #           (`DocumentsController`, `DocumentDeposit`).
  #
  # Une activité dont le membre n'est pas formateur → 404, jamais 403.
  class TrainerController < BaseController
    before_action :require_asbl_member!
    before_action :require_trainer!

    def index
      return if redirige_vers_react

      activities = trainer_activities.all
      ids = activities.map(&:id)
      sessions = ids.index_with { |id| [] }
      MySemisto::AcademySessions.for_many(ids).each { |r| sessions[r.bucket_id] << r.recordable }

      today = Date.current
      @sessions = sessions
      @seats = ::Academio::SeatCounts.by_activity(ids)
      upcoming, past = activities.partition { |a| (last_day(a, sessions[a.id]) || today) >= today }
      @upcoming = upcoming.sort_by { |a| first_day(a, sessions[a.id]) || Date.new(9999) }
      @past = past.sort_by { |a| last_day(a, sessions[a.id]) }.reverse

      @resources = trainer_activities.hub_ids.filter_map do |hub_id|
        hub = Hub.find(hub_id)
        items = MySemisto::TrainerResources.new(hub).items
        [ hub, items ] if items.any?
      end
      @several_hubs = trainer_activities.hub_ids.size > 1
    end

    def show
      @activity = trainer_activities.find(params[:id]) or raise ActiveRecord::RecordNotFound
      return if redirige_vers_react_sauf_ancienne(id: @activity.id)

      @rights = MySemisto::ActivityRights.for(current_member, @activity)
      @sessions = MySemisto::AcademySessions.for(@activity)
      @seats = ::Academio::SeatCounts.for(@activity)
      @documents_by_session = MySemisto::ActivityDocuments.for(@activity).group_by(&:schedule_entry_id)
      @general_documents = @documents_by_session[nil] || []
      # Une session Semisto Experience retenue pour ce membre : sa page de suivi
      # (inscrits, email groupé, présences, frais) reste celle d'Experience.
      @experience = ExperienceProposal.where(status: "selected", project_id: @activity.id,
                                             experience_trainer_id: ExperienceTrainer.for_member(current_member).select(:id)).exists?
    end

    # Un fichier des ressources partagées : seulement s'il appartient au dossier
    # partagé d'un hub où le membre forme — sinon 404.
    def resource
      upload = trainer_activities.hub_ids.lazy.filter_map do |hub_id|
        MySemisto::TrainerResources.new(Hub.find(hub_id)).find_upload(params[:id])
      end.first
      raise ActiveRecord::RecordNotFound unless upload&.recordable&.file&.attached?

      redirect_to rails_blob_path(upload.recordable.file, disposition: "attachment")
    end

    private

    def trainer_activities
      @trainer_activities ||= MySemisto::TrainerActivities.for(current_member)
    end

    def require_trainer!
      raise ActiveRecord::RecordNotFound unless trainer_activities.any?
    end

    def first_day(activity, entries)
      entries.filter_map { |e| e.starts_at&.to_date }.min || activity.starts_on
    end

    def last_day(activity, entries)
      entries.filter_map { |e| (e.ends_at || e.starts_at)&.to_date }.max || activity.ends_on || activity.starts_on
    end
  end
end

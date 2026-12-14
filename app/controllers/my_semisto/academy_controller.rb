module MySemisto
  # ISC-264/265 — Semisto Academy : liste des activités du membre en 3 sections
  # (En cours / À venir / Passées) et fiche d'une activité (session vedette, infos
  # pratiques, timeline, documents, feedback membre, covoiturage, trombinoscope).
  # Les droits sont résolus au niveau modèle (MySemisto::ActivityRights) : une
  # activité non accessible → 404 (jamais 403).
  class AcademyController < BaseController
    before_action :require_asbl_member!
    include MySemisto::FicheLoader

    # 2026-10-28 (Michael) — « Mes formations » est l'espace des participant·es.
    # Un formateur sans inscription a le sien : l'Espace formateur.
    def index
      if MySemisto::TrainerActivities.for(current_member).any? && !accessible.beyond_training_any?
        return redirect_to(my_semisto_path("/trainer"))
      end

      return if redirige_vers_react

      @activities = accessible.all
      ids = @activities.map(&:id)
      @session_counts = MySemisto::AcademySessions.counts_for(ids)
      @document_counts = MySemisto::ActivityDocuments.counts_for(ids)
      @album_flags = MySemisto::ActivityAlbums.flags_for(ids)
    end

    def show
      activity = accessible.find(params[:id]) or raise ActiveRecord::RecordNotFound
      rights = MySemisto::ActivityRights.for(current_member, activity)
      if rights.trainer_only?
        return redirect_to(my_semisto_path("/trainer/#{activity.id}"))
      end

      # Le dépôt de documents d'un formateur passe par l'envoi direct du membre
      # (`training_document`, `ApiDirectUpload::MEMBER_PURPOSES`) : l'écran React
      # (`DepotDocuments`) le porte, la fiche redirige pour lui aussi.
      return if redirige_vers_react_sauf_ancienne(id: activity.id)

      load_fiche(activity)
    end

    private

    def accessible
      MySemisto::AccessibleActivities.for(current_member)
    end
  end
end

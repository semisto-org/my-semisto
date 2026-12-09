module Academio
  # 2026-10-06 — la liste de TOUTES les personnes inscrites à une activité de
  # l'Academy, une ligne par personne (et non par inscription : quelqu'un qui a
  # suivi trois formations est une personne, pas trois lignes). Filtre par type
  # d'activité et par session, recherche dans tous les champs texte du contact. Une inscription
  # annulée ne fait pas d'une personne une participante.
  class ParticipantsController < InterfaceController
    self.interface_key = "academio"

    include Academio::ContactsDirectory

    def index
      return redirige_vers_react # les participant·es sont en React (`/app/academy/annuaire`)

      @types = current_hub.training_types.order(:name)
      @type = @types.find_by(id: params[:type_id]) if params[:type_id].present?
      # 2026-10-28 (Michael) — filtrer aussi par SESSION : la plus récente en tête.
      # Les dates viennent des séances (2026-11-27), repli sur la fiche.
      @sessions = Project.preload_academy_session_bounds(academy_projects.to_a)
                         .sort_by { |s| [ -(s.academy_first_day || Date.new(0)).jd, s.name ] }
      @session = @sessions.find { |s| s.id == params[:session_id].to_i } if params[:session_id].present?
      @q = params[:q].to_s.strip

      inscriptions = academy_participants.where.not(status: "cancelled")
      inscriptions = inscriptions.where(recordings: { bucket_id: academy_projects.where(training_type_id: @type.id).select(:id) }) if @type
      inscriptions = inscriptions.where(recordings: { bucket_id: @session.id }) if @session

      scope = current_hub.contacts.where(id: inscriptions.select(:contact_id))
      scope = scope.recherche_complete(@q) if @q.present?
      paginate_contacts(scope.includes(:member).tries_par_nom_affiche)

      # Les activités de chaque personne de la page, de la plus récente à la plus
      # ancienne — en une requête.
      rows = inscriptions.where(contact_id: @contacts.map(&:id))
                         .joins("JOIN projects ON projects.id = recordings.bucket_id")
                         .order(Arel.sql("projects.starts_on DESC NULLS LAST, projects.name"))
                         .pluck("participants.contact_id", "projects.id", "projects.name")
      projects = Project.where(id: rows.map(&:second)).includes(tools: :root_recording).index_by(&:id)
      @activities_by_contact = rows.group_by(&:first)
                                   .transform_values { |r| r.map { |_, id, _| projects[id] }.compact.uniq }
      # Refonte, étape 6 — l'historique en un coup d'œil : sessions suivies,
      # retours donnés, solde dû (Academio::PeopleHistory).
      @summaries = people_history.summaries(@contacts.map(&:id))
    end
  end
end

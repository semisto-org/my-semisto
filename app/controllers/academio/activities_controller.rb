module Academio
  # Phase 6b.1 — la lentille Academio. ISC-840 (epic #1013) : la fiche d'une
  # SESSION a quitté la lentille — elle s'ouvre sur la page de son outil
  # « Formation », dans le projet (`training_path`).
  #
  # Refonte, étape 6 (2026-10-16) — « Activités » est désormais le CATALOGUE.
  # Le vocabulaire est celui décidé par Michael le 2026-10-05 : une ACTIVITÉ est
  # une entrée du catalogue (`TrainingType`, 5 à 10 par hub) ; une SESSION est un
  # projet `kind: academy` qui en est une édition datée. La page d'un type
  # (`show`) liste ses sessions et offre « Organiser une session ».
  class ActivitiesController < InterfaceController
    self.interface_key = "academio"

    # La frise de la saison, en tête de page : dix mois (Michael, 2026-10-28).
    FRISE_MOIS = 10

    # 2026-10-28 (Michael) — « Activités » est l'accueil de la lentille, et ce
    # qu'on veut y voir en arrivant, ce sont les SESSIONS : la plupart des types
    # d'activité sont vides, un bloc par type cachait l'essentiel. En tête, la
    # frise de la saison (ex-onglet « Saison ») ; dessous, toutes les sessions,
    # à venir puis passées (repliées). Le catalogue des types a son onglet
    # secondaire (`academio/types`), le Carnet son onglet « Idées ».
    def index
      return redirige_vers_react # l'accueil d'Academy est en React (`/app/academy`)

      sessions = load_sessions(hub_academy_projects)
      @zone_upcoming, @zone_past = zones(sessions)
      @inscrits_par_session = inscrits_par_session(sessions.map(&:id))
      @categories_quota_by_activity = quotas(sessions.map(&:id))
      @workflow_lines = WorkflowGlance.lines(sessions)
      @this_week = WorkflowGlance.this_week(sessions)
      load_frise
    end

    # La page d'une ACTIVITÉ du catalogue : ses sessions, à venir puis passées
    # (repliées), ses prochaines séances, et le geste « Organiser une session ».
    def show
      @type = current_hub.training_types.find(params[:id])
      return redirige_vers_react(id: @type.id) # sa page est en React (`/app/academy/types/:id/sessions`)

      sessions = load_sessions(hub_academy_projects.where(training_type_id: @type.id))
      @zone_upcoming, @zone_past = zones(sessions)
      @inscrits_par_session = inscrits_par_session(sessions.map(&:id))
      @categories_quota_by_activity = quotas(sessions.map(&:id))
      @workflow_lines = WorkflowGlance.lines(sessions)
      @upcoming = upcoming_sessions(sessions.map(&:id)).limit(5).to_a
    end

    # 2026-10-28 (Michael) — « Ajouter une activité » : d'abord le type (une
    # carte par type du catalogue), puis le formulaire de la session, pré-rempli
    # du gabarit de ce type. Le type voyage dans l'URL : changer de type, c'est
    # revenir aux cartes.
    def new
      return redirige_vers_react # « Ajouter une activité » est en React (`/app/academy/nouvelle`)

      @types = current_hub.training_types.order(:name).to_a
      type = current_hub.training_types.find_by(id: params[:training_type_id])
      return unless type

      @form = NewSession.for_type(current_hub, type)
      load_session_referentials
    end

    def create
      @form = NewSession.new(hub: current_hub, **session_params)
      if (project = @form.save(creator: Current.user))
        redirect_to participant_list_overview_path(project.training_root), notice: t("flash.academio_activities.created")
      else
        @types = current_hub.training_types.order(:name).to_a
        # Sans type valable (forgé, ou d'un autre hub), on revient aux cartes.
        @form.training_type ? load_session_referentials : @form = nil
        render :new, status: :unprocessable_content
      end
    end

    private

    def session_params
      params.require(:session).permit(:training_type_id, :name, :training_location_id, :price_euros, :deposit_euros,
                                      :vat_rate, :max_participants, :registration_mode, :requires_accommodation,
                                      :start_workflow, facilitator_ids: [], days: %i[date starts ends])
            .to_h.symbolize_keys
    end

    # Les lieux compatibles avec le type d'abord ; les animateur·rices de
    # l'annuaire Academy, plus ceux déjà choisis.
    def load_session_referentials
      type_id = @form.training_type_id
      @locations = current_hub.training_locations.order(:name).to_a
                              .partition { |l| l.compatible_training_type_ids.map(&:to_i).include?(type_id) }.flatten
      @facilitator_candidates = Contact.animateurs_proposables(current_hub, @form.facilitator_ids)
      @selected_facilitators = current_hub.contacts.where(id: @form.facilitator_ids).tries_par_nom_affiche
    end

    # La FRISE : dix mois, une ligne par type d'activité (sinon la session), un
    # bloc par séance ; les congés ont leur ligne, en bas. Les conflits (congé,
    # même lieu, même formateur·rice) cerclent le bloc (Academio::SeasonConflicts).
    def load_frise
      @first = month_param(:debut) || Date.current.beginning_of_month
      @last = (@first >> (FRISE_MOIS - 1)).end_of_month
      @months = (0...FRISE_MOIS).map { |i| @first >> i }
      recs = seances_between(@first, @last)
      holidays = current_hub.training_holidays.where(date: @first..@last).to_a
      @conflicts = SeasonConflicts.for(recs, hub: current_hub, holidays: holidays)
      @holiday_ranges = helpers.academio_holiday_ranges(holidays)
      @rows = recs.group_by { |rec| rec.bucket.training_type || rec.bucket }
                  .sort_by { |owner, rows| [ rows.map { |r| r.recordable.starts_at }.min, owner.name ] }
      load_frise_tooltips(recs)
    end

    # L'INFOBULLE d'un bloc (2026-10-28, Michael : « au survol, les infos les
    # plus importantes pour le coordinateur ») : inscrit·es / places, workflow,
    # animateur·rices. Quatre requêtes pour toute la frise, pas une par bloc.
    def load_frise_tooltips(recs)
      sessions = recs.map(&:bucket).uniq
      ids = sessions.map(&:id)
      @frise_enrolled = inscrits_par_session(ids)
      @frise_quotas = quotas(ids)
      @frise_workflow = WorkflowGlance.lines(sessions)
      contact_ids = (sessions.flat_map(&:facilitator_ids) + recs.flat_map { |rec| rec.recordable.facilitator_ids }).uniq
      @frise_facilitators = contact_ids.empty? ? {} : current_hub.contacts.where(id: contact_ids).to_a.to_h { |c| [ c.id, c.display_name ] }
    end

    # Séances datées des sessions actives du hub, hors sessions annulées (#995)
    # et séances annulées (ISC-1038, #1161).
    def seances_between(first, last)
      ids = current_hub.projects.active.where(kind: "academy", is_template: false).pluck(:id)
      return [] if ids.empty?

      visible_recordings.active
        .not_in_cancelled_activity
        .without_cancelled_events
        .where(recordable_type: "ScheduleEntry", bucket_id: ids)
        .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
        .where("se.starts_at IS NOT NULL")
        .where("se.starts_at <= ? AND COALESCE(se.ends_at, se.starts_at) >= ?", last.end_of_day, first.beginning_of_day)
        .order(Arel.sql("se.starts_at ASC"))
        .preload(:recordable, bucket: [ :training_type, :training_location, { tools: :root_recording } ])
        .to_a
    end

    def month_param(key)
      Date.strptime(params[key].to_s, "%Y-%m")
    rescue Date::Error
      nil
    end

    # Les projets `kind: academy`, actifs et non-template, du hub courant. Le scope
    # par hub (current_hub.projects) garantit l'isolation stricte (ISC-204).
    def hub_academy_projects
      accessible_projects.active.where(kind: "academy", is_template: false)
    end

    # Les dates d'une session vivent sur ses séances (2026-11-27, Michael : une
    # semaine planifiée du 15 au 19 mars s'affichait « date à fixer », la fiche
    # n'ayant pas de `starts_on`). Une requête pour toute la liste.
    def load_sessions(scope)
      sessions = scope.includes(:pole, :members, :training_type, :training_location,
                                tools: :root_recording) # ISC-840 — la carte mène à l'outil « Formation »
                      .to_a
      Project.preload_academy_session_bounds(sessions)
    end

    # Faite ou annulée (#995 : « annulée » se dit `academy_cancelled?`, la même
    # règle que le scope SQL qui filtre les séances).
    def passee?(session)
      session.academy_cancelled? || session.academy_status == "done"
    end

    # DEUX ZONES (passe UX/CDO 2026-07-14) : « À venir » par DATE croissante, c'est
    # ce qu'on vient chercher ; le passé, du plus récent au plus ancien, replié.
    def zones(sessions)
      by_date = ->(a) { [ a.academy_first_day || Date.new(9999), a.name ] }
      upcoming, past = sessions.partition { |s| !passee?(s) }
      [ upcoming.sort_by(&by_date), past.sort_by(&by_date).reverse ]
    end

    # Les INSCRITS (registered|confirmed) — même définition que le Remplissage.
    def inscrits_par_session(ids)
      Recording.active
               .where(recordable_type: "Participant", bucket_id: ids)
               .joins("JOIN participants p ON p.id = recordings.recordable_id")
               .where(p: { status: %w[registered confirmed] })
               .group("recordings.bucket_id")
               .count
    end

    # Σ quota des catégories — REPLI de la capacité quand la session ne déclare pas
    # de places (cf. AcademioHelper#academy_capacity).
    def quotas(ids)
      Recording.active
               .where(recordable_type: "ParticipantCategory", bucket_id: ids)
               .joins("JOIN participant_categories pc ON pc.id = recordings.recordable_id")
               .group("recordings.bucket_id")
               .sum(Arel.sql("COALESCE(pc.quota, 0)"))
    end

    def upcoming_sessions(ids)
      visible_recordings.active
               .not_in_cancelled_activity # #995 — une session annulée n'a plus de « prochaine séance »
               .where(recordable_type: "ScheduleEntry", bucket_id: ids)
               .joins("JOIN schedule_entries se ON se.id = recordings.recordable_id")
               .where("se.starts_at IS NOT NULL")
               .where("COALESCE(se.ends_at, se.starts_at) >= ?", Time.current.beginning_of_day)
               .order(Arel.sql("se.starts_at ASC"))
               .preload(:recordable, :bucket)
    end
  end
end

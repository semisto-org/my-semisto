class ScheduleEntriesController < ApplicationController
  include ScheduleEntryComposition

  before_action :require_hub
  before_action :set_entry, only: %i[show edit update destroy ical meeting_start meeting_end meeting_held meeting_mode]

  # Phase 12 T1 — les refus du MODÈLE (garde organisateur, transition illégale)
  # redeviennent des phrases sur la fiche. Le bouton n'est pas rendu aux
  # non-organisateurs ; ces rescues attrapent le POST forgé et la course (deux
  # organisateurs qui cliquent en même temps).
  rescue_from ScheduleEntry::NotOrganizerError do
    redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.meeting_organizers_only")
  end
  rescue_from ScheduleEntry::MeetingStateError do
    redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.meeting_wrong_state")
  end
  # ISC-1256/1260 (#1255) — les deux refus du mode réunion, redevenus des
  # phrases. Ils ne sont pas atteignables par les affordances (le menu ne rend
  # l'entrée ni pendant la réunion ni hors des organisateurs) : ces rescues
  # attrapent le POST forgé et la course — deux organisateurs, deux onglets.
  rescue_from ScheduleEntry::MeetingRunning do
    redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.meeting_mode_running")
  end
  rescue_from ScheduleEntry::NotAMeeting do
    redirect_to schedule_entry_path(@recording), alert: t("flash.schedule_entries.not_a_meeting")
  end

  # Détail d'un événement (art. 1120). La modale au clic sur une entrée du
  # calendrier v1 (Turbo Frame) reste rendue ici ; la page permalien vit dans
  # l'app React (`/app/meetings/:id` pour une réunion, `/app/events/:id` sinon),
  # après la garde de la spine (`set_entry`) : un événement introuvable ou d'un
  # autre hub reste un 404, jamais une redirection.
  def show
    return redirect_to(@entry.meeting_mode? ? "/app/meetings/#{@recording.id}" : "/app/events/#{@recording.id}") unless turbo_frame_request?

    @members = @schedule_recording.bucket.people_candidates # #876
    # ISC-449 — le fil hérité de la spine. Il manquait : l'événement était le
    # dernier recordable de Projecto sans commentaires, alors que Basecamp propose
    # « Add your comment… » sous chaque événement.
    @comments = @recording.comments.includes(:recordable, :creator)
    # Phase 12 T1 (ISC-810) — les éditions voisines du même type, bornées à ce
    # que CE lecteur a le droit de voir (la garde vit au modèle).
    @previous_meeting = @entry.previous_meeting(Current.user)
    @next_meeting = @entry.next_meeting(Current.user)
    # T6 (ISC-810/817) — « La dernière fois » : nil quand il n'y a rien à se
    # rappeler (pas de type, ou aucune édition précédente VISIBLE), et l'encart
    # ne se rend alors pas du tout.
    @recap = MeetingRecap.for(entry: @entry, viewer: Current.user)
    @recording.mark_read!(Current.user)
  end

  # Phase 12 T1 (ISC-818/D9) — démarrer/terminer la réunion, à la main, par un
  # organisateur. La légalité (qui, quand) vit sur le MODÈLE ; ici on ne fait
  # que traduire le geste en redirection Turbo vers la fiche, qui rend l'état.
  def meeting_start
    @entry.start_meeting!(Current.user)
    redirect_to schedule_entry_path(@recording), notice: t("flash.schedule_entries.meeting_started")
  end

  def meeting_end
    @entry.end_meeting!(Current.user)
    redirect_to schedule_entry_path(@recording), notice: t("flash.schedule_entries.meeting_ended")
  end

  # T10 (retour de vérification prod, 2026-09-01) — « CETTE RÉUNION A EU LIEU ».
  # Une réunion tenue sans que personne n'ait cliqué « Démarrer » restait
  # bloquée avant l'après pour toujours (compte rendu, tri des actions, « La
  # dernière fois » de l'édition suivante). Ce geste pose les deux horodatages
  # d'un coup, aux horaires prévus par défaut, corrigeables. La légalité (qui,
  # quand, cohérence des heures) vit au MODÈLE ; ici on ne fait que composer les
  # champs date+heure du DS et traduire le geste en redirection.
  def meeting_held
    combine_date_time!(params[:schedule_entry], :meeting_started_at, :meeting_ended_at)
    p = params.fetch(:schedule_entry, {}).permit(:meeting_started_at, :meeting_ended_at)
    @entry.record_past_meeting!(Current.user,
                                started_at: parse_time(p[:meeting_started_at]),
                                ended_at: parse_time(p[:meeting_ended_at]))
    redirect_to schedule_entry_path(@recording), notice: t("flash.schedule_entries.meeting_held")
  end

  # ISC-1255 (#1255) — ACTIVER / DÉSACTIVER le mode réunion, depuis le menu ···
  # de la fiche. La valeur est EXPLICITE (`enabled`) et non une bascule : rejouer
  # le même PATCH deux fois laisse le même état, ce qui rend le geste sûr sous un
  # double clic et sous deux onglets. Les trois refus (annulé, non-organisateur,
  # réunion en cours) vivent au MODÈLE ; ici on ne fait que les traduire.
  def meeting_mode
    wanted = ActiveModel::Type::Boolean.new.cast(params[:enabled]) || false
    @entry.set_meeting_mode!(wanted, Current.user)
    notice = wanted ? t("flash.schedule_entries.meeting_mode_on") : t("flash.schedule_entries.meeting_mode_off")
    redirect_to schedule_entry_path(@recording), notice: notice
  end

  # New-event composer (ISC-164). Rendered standalone or inside a Turbo frame.
  # `date` (YYYY-MM-DD) — posé au clic sur une case du calendrier : le composer
  # s'ouvre prérempli à ce jour (9 h par défaut), parité Basecamp art. 1120.
  def new
    @schedule = visible_recording!("Schedule", params[:schedule_id])
    target = cible_du_composer_react(@schedule) if composer_react_possible?
    return if target && redirige_vers_react(hub: current_hub.id, target_project_id: target, date: date_du_composer_react,
                                                       return_to: calendar_path(project_ids: [ target ]))

    @entry = ScheduleEntry.new(starts_at: start_for(params[:date]))
    @members = @schedule.bucket.people_candidates # #876
  end

  def create
    schedule = visible_recording!("Schedule", params[:schedule_id])
    recording = create_schedule_entry!(schedule)
    # Calendrier unique (2026-12-15) : l'événement a pu atterrir dans l'Agenda du hub, pas sous `schedule`.
    redirect_to schedule_path(recording.parent, start: recording.recordable.starts_at&.strftime("%Y-%m-%d")),
                notice: t("flash.schedule_entries.added")
  end

  def edit
    return if composer_react_possible? && evenement_lisible_en_react?(@recording) && redirige_vers_react(id: @recording.id)

    @schedule = @recording.parent
    @members  = @schedule.bucket.people_candidates # #876
    @move_projects = move_target_projects
  end

  # Edit honouring the recurring scope (ISC-171): "this" event only, "this and
  # following", or "the whole series". For a non-recurring entry, scope is moot.
  def update
    combine_date_time!(params[:schedule_entry], :starts_at, :ends_at) # #252 — composant date+heure du DS
    # Résolu AVANT toute écriture : un projet cible refusé (404) ne doit pas
    # laisser derrière lui des horaires enregistrés à moitié.
    target = requested_target_project(@recording)
    # Le geste entier (portée récurrente, déménagement, trace, notifications)
    # vit dans `ScheduleEntryComposition#update_schedule_entry!` depuis la parité
    # interface ↔ API : l'API l'emprunte tel quel.
    update_schedule_entry!(@recording, @entry, scope: recurring_scope, cible: target)
    @schedule_recording = @recording.parent if target
    redirect_to schedule_path(@schedule_recording, start: @entry.starts_at&.strftime("%Y-%m-%d")),
                notice: target ? t("flash.schedule_entries.moved", project: target.name) : t("flash.schedule_entries.updated")
  end

  # Delete honouring the recurring scope (ISC-171). Deleting/archiving the
  # series stops future occurrences; past instances are kept.
  def destroy
    destroy_schedule_entry!(@recording, @entry, scope: recurring_scope)
    redirect_to schedule_path(@schedule_recording), notice: t("flash.schedule_entries.deleted")
  end

  # ISC-170 — « Ajouter à mon agenda… ». Un seul événement, en pièce jointe : on
  # emporte une journée de chantier dans son téléphone sans s'abonner au calendrier
  # entier du projet. Une série emporte sa RRULE, donc toutes ses occurrences.
  def ical
    send_data IcalFeed.new(name: @recording.title, recordings: [ @recording ]).to_s,
              type: "text/calendar", disposition: "attachment",
              filename: "#{@recording.title.parameterize.presence || 'evenement'}.ics"
  end

  private

  # Le composer React (`/app/events/new`, `/app/events/:id/edit`) remplace la PAGE v1. Restent servis : la
  # modale Turbo du calendrier v1 (une requête Turbo Frame) et
  # `?ancienne=1` (l'écran React y renvoie pour un texte d'hébergement ou de repas qui porte une
  # pièce jointe, que son éditeur ne garde pas).
  def composer_react_possible?
    !turbo_frame_request? && params[:ancienne].blank?
  end

  # Le calendrier cible du composer React : le projet de ce calendrier, quand la personne l'a parmi ses cibles
  # (sinon l'écran retomberait en silence sur l'Agenda du hub, et l'événement atterrirait ailleurs que prévu :
  # la page v1 reste servie). nil : pas de redirection.
  def cible_du_composer_react(schedule)
    Project.calendar_targets_for(Current.user, current_hub).where(id: schedule.bucket_id).pick(:id)
  end

  def date_du_composer_react
    params[:date].to_s if params[:date].to_s.match?(/\A\d{4}-\d{2}-\d{2}\z/)
  end

  # L'API que lit l'écran (`GET /my/events/:id/edit`) cherche l'événement avec la garde de lecture de
  # l'API, hors corbeille : ce qu'elle ne rendrait pas répondrait 404 dans l'écran React.
  def evenement_lisible_en_react?(recording)
    Recording.visible_to(Current.user, current_hub).where(status: %w[active archived]).exists?(recording.id)
  end

  # Les projets où l'événement peut aller : ceux où l'on ÉCRIT (la même porte
  # que la création depuis le calendrier du hub — `CalendarController#
  # active_member_projects`), et toujours son projet actuel, même rangé :
  # sans lui, le champ présélectionnerait un autre projet et « Enregistrer »
  # déménagerait l'événement sans que personne l'ait demandé.
  def move_target_projects
    possible = Project.accessible_to(Current.user, current_hub)
                       .active.where(is_template: false)
                       .with_calendar.includes(:pole).order(:name).to_a
    ([ @recording.bucket ] | possible).compact
  end

  def set_entry
    @recording = visible_recording!("ScheduleEntry", params[:id])
    @entry = @recording.recordable
    @schedule_recording = @recording.parent
  end
end

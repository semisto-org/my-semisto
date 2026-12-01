require "test_helper"

# Le composer et la page d'un événement de projet. L'écran du calendrier de
# projet, lui, n'existe plus (2026-10-29) : son adresse renvoie au calendrier du
# hub filtré sur le projet, dont la grille et l'agenda ont leurs propres tests.
class ScheduleWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  test "add an event to the schedule" do
    assert_difference -> { ScheduleEntry.count }, 1 do
      post schedule_schedule_entries_path(@schedule),
           params: { schedule_entry: { title: "Atelier taille", starts_at: "2026-07-01T10:00", all_day: "0", location: "Verger" } }
    end
    # Le calendrier de projet n'est plus un écran (2026-10-29) : on retombe sur
    # le calendrier du hub, filtré sur le projet, au mois de l'événement.
    follow_redirect!
    assert_redirected_to calendar_path(project_ids: [ @project.id ], month: "2026-07")
    follow_redirect!
    assert_match "Atelier taille", response.body
  end

  # 1120 — édition + suppression d'un événement depuis le calendrier (parité Basecamp).
  test "édite et supprime un événement" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 7, 1, 14), location: "Verger"),
                             title: "Atelier sécateur")

    # La page d'édition s'affiche, préremplie.
    get edit_schedule_entry_path(rec)
    assert_response :success
    assert_select "[data-testid=schedule-entry-edit-form]", 1
    assert_select "input[name=?][value=?]", "schedule_entry[title]", "Atelier sécateur"

    # Mise à jour du titre + lieu.
    patch schedule_entry_path(rec), params: { schedule_entry: { title: "Atelier sécateur (reporté)", location: "Serre" } }
    assert_response :redirect
    assert_equal "Atelier sécateur (reporté)", rec.reload.title
    assert_equal "Serre", rec.recordable.reload.location

    # Suppression → l'événement part à la corbeille.
    delete schedule_entry_path(rec)
    assert_response :redirect
    assert_equal "trashed", rec.reload.status
  end

  # inc. 4 (parité academy_training_sessions) — logistique d'événement : RDV,
  # hébergement, repas, à emporter, animateurs. Réservée aux ACTIVITÉS Academy
  # depuis la décision Michael du 2026-08-01 : c'est là qu'un point de rendez-vous
  # et un « à emporter » veulent dire quelque chose.
  test "le composer expose la section logistique sur une activité Academy" do
    get new_schedule_schedule_entry_path(academy_schedule)
    assert_response :success
    assert_select "[data-testid=logistics-section]"
    %w[meeting-point accommodation-info meals-info packing-list session-facilitators-field].each do |tid|
      assert_select "[data-testid=#{tid}]", 1
    end
  end

  test "le composer de Projecto n'expose PAS la logistique" do
    # Le projet de ce test est un cercle : ni RDV, ni hébergement, ni à-emporter.
    get new_schedule_schedule_entry_path(@schedule)
    assert_response :success
    assert_select "[data-testid=logistics-section]", 0
    %w[meeting-point accommodation-info meals-info packing-list session-facilitators-field].each do |tid|
      assert_select "[data-testid=#{tid}]", 0
    end

    # Ni le calendrier général, qui est cross-projet et donc de Projecto.
    get new_calendar_event_path
    assert_response :success
    assert_select "[data-testid=logistics-section]", 0
  end

  test "la fiche d'événement n'affiche la logistique que dans Academy" do
    academy = Recording.compose!(bucket: academy_schedule.bucket, creator: @user, parent: academy_schedule,
                                 recordable: ScheduleEntry.new(starts_at: 3.days.from_now, meeting_point: "8h30 au parking"),
                                 title: "Sortie forêt-jardin")
    get schedule_entry_path(academy)
    assert_select "[data-testid=event-logistics]", 1

    projecto = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                  recordable: ScheduleEntry.new(starts_at: 3.days.from_now, meeting_point: "8h30 au parking"),
                                  title: "Réunion de cercle")
    get schedule_entry_path(projecto)
    assert_select "[data-testid=event-logistics]", 0
  end

  test "création d'un événement avec logistique complète" do
    animatrice = @hub.contacts.create!(kind: "person", first_name: "Iris", last_name: "Formatrice")
    post schedule_schedule_entries_path(@schedule), params: { schedule_entry: {
      title: "Sortie forêt-jardin", starts_at: "2026-07-10T09:00",
      meeting_point: "8h30 au parking", accommodation_info: "Gîte des 4 Sources",
      meals_info: "Repas partagé le midi", packing_list: "Bottes\nGourde\nSécateur",
      facilitator_ids: [ animatrice.id ]
    } }
    entry = ScheduleEntry.order(:created_at).last
    assert_equal "8h30 au parking", entry.meeting_point
    assert_equal "Gîte des 4 Sources", entry.accommodation_info.to_plain_text
    assert_equal [ "Bottes", "Gourde", "Sécateur" ], entry.packing_list
    assert_equal [ animatrice.id ], entry.facilitator_ids
    assert_equal [ animatrice ], entry.facilitators.to_a
    assert entry.logistics?
  end

  test "édition : mise à jour de la logistique" do
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: ScheduleEntry.new(starts_at: 3.days.from_now), title: "Atelier")
    patch schedule_entry_path(rec), params: { schedule_entry: { title: "Atelier", meals_info: "Buffet bio" } }
    assert_response :redirect
    assert_equal "Buffet bio", rec.recordable.reload.meals_info.to_plain_text
  end

  # 1120/1109/1166 — le composer plein expose tous les champs gérés par le backend.
  test "le composer d'événement expose participants et récurrence custom, sans « Mettre en évidence »" do
    get new_schedule_schedule_entry_path(@schedule)
    assert_response :success
    assert_select "[data-testid=schedule-entry-form]", 1
    # 2026-11-27 — « Mettre en évidence » supprimé (Michael).
    assert_select "[data-testid=circle-toggle]", 0
    # 2026-10-28 — Lien, Notes et Compte-rendu ont quitté le composer (Michael).
    assert_select "[data-testid=event-notes]", 0
    assert_select "[data-testid=event-minutes]", 0
    assert_select "input[name='schedule_entry[location]']", 0
    assert_select "[data-testid=participants-field]", 1                 # G4 — chips typeahead (ex-select)
    assert_select "[data-testid=participants-input]", 1
    assert_select "[data-testid=recurrence-select]", 1
    assert_select "[data-testid=custom-weekly]", 1                     # révélé par Stimulus si weekly_custom
    assert_select "[data-testid=custom-monthly]", 1
    assert_select "[data-testid=repeat-until]", 1
  end

  test "création d'un événement avec participants et notes" do
    other = users(:two)
    @project.project_memberships.create!(user: other)
    assert_difference -> { ScheduleEntry.count }, 1 do
      post schedule_schedule_entries_path(@schedule), params: { schedule_entry: {
        title: "Réunion projet", starts_at: "2026-07-02T09:00",
        location: "Serre", notes: "<div>Ordre du jour</div>", participant_ids: [ @user.id, other.id ]
      } }
    end
    entry = ScheduleEntry.order(:created_at).last
    assert_not entry.has_attribute?(:circled)
    assert_equal 2, entry.participants.count
    assert_includes entry.notes.to_plain_text, "Ordre du jour"
  end

  test "création d'une récurrence hebdomadaire personnalisée (intervalle + jours)" do
    post schedule_schedule_entries_path(@schedule), params: { schedule_entry: {
      title: "Permanence", starts_at: "2026-07-02T18:00", recurrence: "weekly_custom",
      interval: "2", weekdays: [ "MO", "WE" ], recurrence_until: "2026-12-31"
    } }
    # La série, pas sa dernière occurrence : le premier mois d'occurrences
    # naît dans la même requête (2026-10-26).
    entry = ScheduleEntry.where.not(recurrence_role: "instance").order(:created_at).last
    assert_equal "weekly_custom", entry.recurrence
    assert_equal "series", entry.recurrence_role
    assert_equal 2, entry.recurrence_config["interval"]
    assert_equal %w[MO WE], entry.recurrence_config["weekdays"]
    assert_equal Date.new(2026, 12, 31), entry.recurrence_until
  end

  # 1120 — l'édition d'une série propose le scope (cet événement / suivants / série).
  test "l'édition d'un événement récurrent expose le sélecteur de scope" do
    series = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                                recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 7, 6, 10),
                                                              recurrence: "weekly", recurrence_role: "series"),
                                title: "Point hebdo")
    get edit_schedule_entry_path(series)
    assert_response :success
    assert_select "[data-testid=scope-selector]", 1
    assert_select "input[name=recurring_scope][value=all]", 1

    # Mise à jour de toute la série.
    patch schedule_entry_path(series), params: { recurring_scope: "all", schedule_entry: { title: "Point hebdo (renommé)" } }
    assert_response :redirect
    assert_equal "Point hebdo (renommé)", series.reload.title
  end

  # ── ISC-162 : ce que montrent les cases (revue de parité du 2026-07-31) ─────
  #
  # Trois écarts constatés à l'écran sur des données réelles, corrigés ici. Le plus
  # traître est l'ordre : les tâches datées sont toutes « journée entière », elles
  # passaient donc devant les événements horodatés et les évinçaient du cap de la
  # case — cocher « Événements et tâches » faisait DISPARAÎTRE les événements.

  # ── Écarts relevés sur le VRAI Basecamp de Michael (2026-07-31) ────────────

  # ── Le champ « Filter… » de Basecamp (mandat Michael du 2026-07-31) ────────

  # ── La vue Agenda (relevée sur le Basecamp de Michael le 2026-08-01) ───────

  # ── Les bandeaux multi-jours (relevés sur le Basecamp de Michael) ──────────

  # ── La rangée d'actions du composer (relevée sur le Basecamp de Michael) ────

  test "le composer propose ses actions en pastilles, sections repliées" do
    get new_schedule_schedule_entry_path(@schedule)
    assert_response :success

    assert_select "[data-testid=composer-chips]", 1
    %w[repeat].each do |key|
      assert_select "[data-testid=chip-#{key}]", 1, "la pastille #{key} doit être proposée"
      assert_select "[data-testid=action-#{key}][hidden]", 1, "la section #{key} part repliée"
      assert_select "[data-testid=action-#{key}-remove]", 1, "et porte sa croix pour y renoncer"
    end
  end

  test "une section déjà remplie s'ouvre d'elle-même à l'édition" do
    entry = ScheduleEntry.new(starts_at: Date.new(2026, 7, 1).in_time_zone.change(hour: 9),
                              recurrence: "weekly", recurrence_role: "series")
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Atelier")

    get edit_schedule_entry_path(rec)
    assert_response :success

    # `data-filled` porte l'information ; le contrôleur Stimulus l'ouvre au connect.
    assert_select "[data-testid=action-repeat][data-filled=true]", 1,
      "une récurrence déjà posée ne doit pas rester cachée derrière une pastille"
  end

  # 2026-10-28 — le composer n'a plus de champ « Lien » : l'enregistrer ne doit
  # pas effacer le lieu déjà posé (API, Google Agenda).
  test "enregistrer le composer garde le lieu déjà posé" do
    entry = ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 9), location: "Verger haut")
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Atelier")

    patch schedule_entry_path(rec), params: { schedule_entry: {
      title: "Atelier", starts_at: entry.starts_at.strftime("%Y-%m-%dT%H:%M") } }
    assert_equal "Verger haut", entry.reload.location
  end

  # ── ISC-166 : RETIRÉ le 2026-07-31 ────────────────────────────────────────
  #
  # Décision Michael : « le champ en langage naturel peut être supprimé, ce n'est
  # pas nécessaire ». Il avait d'abord relevé qu'il ne servait à rien — c'était
  # exact, il était inerte — puis tranché pour le retrait plutôt que la réparation.
  # Basecamp n'a pas ce champ ; la saisie structurée suffit.

  test "le composer ne propose plus de champ en langage naturel" do
    get new_schedule_schedule_entry_path(@schedule)
    assert_response :success
    assert_select "[data-testid=when-natural]", 0
    assert_select "#schedule_entry_starts_at_date", 1, "la saisie structurée reste, elle"
  end

  test "la date structurée est la seule source de l'horaire" do
    post schedule_schedule_entries_path(@schedule), params: {
      schedule_entry: { title: "Réunion", starts_at_date: "2026-06-16", starts_at_time: "14:30",
                        all_day: "0", recurrence: "none" },
      when_natural: "vendredi à 10h" # ignoré : le paramètre n'existe plus dans le formulaire
    }
    entry = Recording.find_by(title: "Réunion").recordable
    assert_equal Date.new(2026, 6, 16), entry.starts_at.to_date
    assert_equal 14, entry.starts_at.hour
  end

  # ── ISC-448/449 : la fiche d'événement en PAGE PLEINE ──────────────────────
  #
  # Décision Michael du 2026-07-31, après avoir vu son Basecamp : la fiche en page
  # pleine est essentielle. Le clic dans la grille ouvrait une modale.

  test "la page d'un événement porte sa date, son auteur et ses actions" do
    entry = ScheduleEntry.new(starts_at: Date.new(2026, 7, 1).in_time_zone.change(hour: 9))
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Atelier taille")

    get schedule_entry_path(rec)
    assert_response :success

    assert_select "[data-testid=event-date-chip]", 1, "la pastille de date, comme chez Basecamp"
    assert_select "[data-testid=event-author]", { text: /#{Regexp.escape(@user.display_name)}/ }
    # Les gestes ont quitté le contenu pour la barre permanente (leur
    # `.perma-toolbar`) : bookmark, « Modifier », puis le ···.
    assert_select "[data-testid=perma-toolbar] [data-testid=pt-bookmark]", 1
    assert_select "[data-testid=perma-toolbar] [data-testid=event-edit]", 1
    # ISC-172 — la gestion vient désormais du partial partagé : mêmes testids que
    # sur un document ou un message, parce que c'est le même bloc.
    assert_select "[data-testid=copy-link]", 1
    assert_select "[data-testid=change-log]", 1
    assert_select "[data-testid=notified]", 1
    assert_select "[data-testid=spine-archive]", 1
    assert_select "[data-testid=spine-trash]", 1
    assert_select "[data-testid=bubble-preset]", 0 # « Remonter » supprimé (2026-11-16)
    assert_select "[data-testid=event-add-to-calendar]", 1, "« Ajouter à mon agenda… », comme sur leur fiche"
    # Basecamp affiche « With : Nobody's been invited » plutôt que de cacher la
    # ligne : « personne » est une réponse, l'absence de ligne n'en est pas une.
    assert_select "[data-testid=event-no-participants]", 1
  end

  test "un événement de plusieurs jours porte DEUX pastilles et sa durée" do
    entry = ScheduleEntry.new(starts_at: Date.new(2026, 8, 3).in_time_zone.change(hour: 9),
                              ends_at: Date.new(2026, 8, 6).in_time_zone.change(hour: 17))
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Chantier de plantation")

    get schedule_entry_path(rec)

    # Relevé sur la fiche de Basecamp : « Aug 9 – Aug 15 », deux pastilles. Une
    # seule sur un chantier d'une semaine ne dit que son début.
    assert_select "[data-testid=event-date-chip] > div", 2
    assert_select "[data-testid=event-when]", { text: /4 jours/ },
      "lire deux dates et compter de tête est le travail que la fiche doit éviter"
  end

  # ISC-449 — l'événement était le DERNIER recordable de Projecto sans fil de
  # commentaires, alors que la spine le lui donne et que Basecamp propose
  # « Add your comment… » sous chaque événement.

  test "un événement porte son fil de commentaires, et on peut y écrire" do
    entry = ScheduleEntry.new(starts_at: Date.new(2026, 7, 1).in_time_zone.change(hour: 9))
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
                             recordable: entry, title: "Atelier")

    get schedule_entry_path(rec)
    assert_select "form[action=?]", schedule_entry_comments_path(rec), 1,
      "le composeur de commentaire doit être là"

    assert_difference -> { Recording.where(recordable_type: "Comment").count }, 1 do
      post schedule_entry_comments_path(rec), params: { comment: { body: "On se retrouve au verger." } }
    end

    get schedule_entry_path(rec)
    assert_match "On se retrouve au verger.", response.body
  end

  # ── Le choix d'affichage se souvient (ISC-163) ─────────────────────────────

  private

  # Une ACTIVITÉ Semisto Academy et son calendrier — c'est l'unique contexte où la
  # logistique d'événement a cours.
  def academy_schedule
    @academy_schedule ||= begin
      activity = Project.create!(hub: @hub, name: "Formation taille douce", kind: "academy", creator: @user)
      activity.project_memberships.create!(user: @user)
      activity.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
    end
  end
end

require "test_helper"

# ISC-837/838 (epic #1013, phase 1) — LA PAGE DE L'OUTIL « FORMATION ».
#
# Elle a absorbé la fiche Academio : ce qui vivait dans un autre shell, derrière un
# grant, vit maintenant dans le projet. Ce test prouve les deux moitiés de la
# promesse — la page PORTE tout ce que la fiche portait (les `data-testid`
# d'origine sont la preuve qu'aucune section n'a été perdue en route), et son
# accès est l'APPARTENANCE AU PROJET, sans aucun `InterfaceGrant`.
class TrainingToolWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # Aucun grant `academio` : il n'ouvre plus que la lentille (ISC-838).

    @type = @hub.training_types.create!(name: "Stage", color: "#22C55E")
    @lieu = @hub.training_locations.create!(name: "Les 4 Sources")
    @activity = Project.create!(hub: @hub, name: "Taille douce", kind: "academy", creator: @user,
                                training_type: @type, training_location: @lieu, max_participants: 12,
                                registration_mode: "open", academy_status: "confirmed",
                                coordinator_note: "Prévoir le café.",
                                starts_on: Date.new(2026, 10, 3), ends_on: Date.new(2026, 10, 4))
    @activity.project_memberships.create!(user: @user)
    @list = @activity.participant_list_root(creator: @user)

    schedule = @activity.install_tool!(kind: "schedule", creator: @user).root_recording
    @session = Recording.compose!(bucket: @activity, creator: @user, parent: schedule,
                                  recordable: ScheduleEntry.new(starts_at: 3.days.from_now.change(hour: 10),
                                                                ends_at: 3.days.from_now.change(hour: 17)),
                                  title: "Week-end 1")
    @cat = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                              recordable: ParticipantCategory.new(label: "Plein", price_cents: 25000, quota: 8),
                              title: "Plein")
    @pack = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                               recordable: TrainingPack.new(name: "Pack duo", price_cents: 45000),
                               title: "Pack duo")
    contact = Contact.create!(hub: @hub, kind: "person", first_name: "Léa", last_name: "Martin")
    @participant = Recording.compose!(bucket: @activity, creator: @user, parent: @list,
                                      recordable: Participant.new(contact: contact, status: "confirmed",
                                                                  source: "manual", participant_category: @cat.recordable),
                                      title: contact.display_name)
  end

  # ── La page de la session et ses onglets sont en React ───────────────────────
  # L'en-tête, les sections de l'ancienne fiche, l'Aperçu (note, séances, fiche,
  # e-mails à venir) et les portes sont ceux de l'app React
  # (api_my_academy_session_test, api_my_academy_session_apercu_test) ; chaque
  # adresse v1 y mène.

  test "le nom par défaut de l'outil est « Formation »" do
    assert_equal "Formation", I18n.t("ui.tool_participant_list")
    assert_equal "Formation", @list.title
  end

  test "chaque onglet v1 de la session mène à son écran React" do
    base = "/app/academy/sessions/#{@list.id}"
    {
      participant_list_path(@list) => base,
      participant_list_overview_path(@list) => "#{base}/overview",
      participant_list_tasks_path(@list) => "#{base}/tasks",
      participant_list_attendance_path(@list) => "#{base}/attendance",
      participant_list_day_of_path(@list) => "#{base}/day-of",
      participant_list_session_feedbacks_path(@list) => "#{base}/feedback",
      participant_list_emails_path(@list) => "#{base}/emails",
      participant_list_finances_path(@list) => "#{base}/finances",
      participant_list_workflow_path(@list) => "#{base}/workflow",
      participant_list_answers_path(@list) => "#{base}/answers",
      new_participant_list_message_path(@list) => "#{base}/messages/new",
      edit_project_training_path(@activity) => "#{base}/settings"
    }.each do |v1, react|
      get v1
      assert_redirected_to react, "#{v1} doit mener à #{react}"
    end
  end

  test "l'ancien lien vers « Encaisser » garde son paramètre" do
    get participant_list_path(@list, collect: @participant.id)
    assert_redirected_to "/app/academy/sessions/#{@list.id}?collect=#{@participant.id}"
  end

  test "un champ de la fiche se modifie sur place et revient à l'Aperçu" do
    patch project_training_path(@activity, retour: "apercu"),
          params: { project: { name: "Taille douce · automne", starts_on: "2026-11-07", ends_on: "" } }
    assert_redirected_to participant_list_overview_path(@list)
    @activity.reload
    assert_equal "Taille douce · automne", @activity.name
    assert_equal Date.new(2026, 11, 7), @activity.starts_on
    assert_nil @activity.ends_on, "une date vidée efface la date (#806)"

    patch project_training_path(@activity, retour: "apercu"), params: { project: { max_participants: 16, training_location_id: "" } }
    assert_equal 16, @activity.reload.max_participants
    assert_nil @activity.training_location_id

    # Sans `retour`, l'écriture revient aux Réglages, comme avant.
    patch project_training_path(@activity), params: { project: { coordinator_note: "Clés chez Anne." } }
    assert_redirected_to edit_project_training_path(@activity)

    # Un nom vide est refusé, et se dit.
    patch project_training_path(@activity, retour: "apercu"), params: { project: { name: "" } }
    assert_redirected_to participant_list_overview_path(@list)
    assert flash[:alert].present?
    assert_equal "Taille douce · automne", @activity.reload.name
  end

  # ── Refonte, étape 6 — l'onglet « Tâches » ─────────────────────────────────

  test "« Activer les tâches » installe l'outil To-dos, sans rien poser" do
    assert_no_difference -> { Todo.count } do
      post seed_participant_list_tasks_path(@list)
    end
    assert_redirected_to participant_list_tasks_path(@list)
    assert Academio::SessionTasks.todoset(@activity)
  end

  test "on coche et on ajoute une tâche sans quitter la session" do
    post seed_participant_list_tasks_path(@list)
    root = Academio::SessionTasks.todoset(@activity)
    assert root, "« Activer les tâches » installe l'outil To-dos"

    onglet = participant_list_tasks_path(@list)
    post todoset_todos_path(root, retour: "session"),
         params: { todo: { title: "Appeler la salle", due_on: "2026-10-30", assignee_ids: [ "" ] } },
         headers: { "HTTP_REFERER" => onglet }
    assert_redirected_to onglet
    tache = Recording.active.find_by(bucket: @activity, recordable_type: "Todo", title: "Appeler la salle")
    assert tache

    patch todo_path(tache), headers: { "HTTP_REFERER" => onglet }
    assert_redirected_to onglet
    assert tache.recordable.reload.completed?
  end

  test "l'Aperçu n'existe que pour une formation" do
    cercle = Project.create!(hub: @hub, name: "Cercle", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", creator: @user).root_recording
    get participant_list_overview_path(liste)
    assert_response :not_found
  end

  test "le parcours de la session se dérive de son état" do
    @activity.update!(academy_status: "planned", registration_mode: "closed",
                      starts_on: 10.days.from_now.to_date, ends_on: 11.days.from_now.to_date)
    assert_equal "preparing", @activity.academy_stage
    @activity.update!(registration_mode: "open")
    assert_equal "open", @activity.academy_stage
    @activity.update!(academy_status: "confirmed")
    assert_equal "confirmed", @activity.academy_stage
    # 2026-10-28 — « en cours » se lit sur les séances : celle du setup, dans 3 jours.
    assert_equal 3.days.from_now.to_date, @activity.academy_first_day
    assert_equal "running", @activity.academy_stage(today: 3.days.from_now.to_date)
    @activity.update!(academy_status: "done")
    assert_equal "done", @activity.academy_stage
    assert_equal "closed", @activity.academy_stage(closed: true)
    @activity.update!(academy_status: "cancelled")
    assert_equal "cancelled", @activity.academy_stage
  end

  # Un outil `participant_list` posé sur un projet NON-academy garde son écran :
  # rien de la formation ne s'y invite.
  test "sur un projet non-academy, l'écran reste le bureau des inscriptions" do
    cercle = Project.create!(hub: @hub, name: "Cercle jardinage", kind: "circle", creator: @user)
    cercle.project_memberships.create!(user: @user)
    liste = cercle.install_tool!(kind: "participant_list", creator: @user).root_recording

    # Une liste vide mène à l'accueil React du projet ; `?ancienne=1` garde la page v1 (voir redirections_react_test).
    get participant_list_path(liste, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=training-header]", false
    assert_select "[data-testid=activity-registration]", false
    assert_select "[data-testid=training-settings]", false
  end

  # ── ISC-838 — l'accès est l'appartenance au projet ─────────────────────────
  test "un membre du projet SANS grant academio lit la page et bascule une présence" do
    membre = users(:two)
    @activity.project_memberships.create!(user: membre)
    assert_not InterfaceGrant.exists?(user: membre, interface: "academio")

    sign_in_as membre
    post switch_hub_path(@hub)

    get participant_list_path(@list)
    assert_redirected_to "/app/academy/sessions/#{@list.id}"

    # La matrice de présences — sous-page de l'outil depuis ISC-841 — s'ouvre et bascule.
    get participant_list_attendance_path(@list)
    assert_redirected_to "/app/academy/sessions/#{@list.id}/attendance"

    assert_difference -> { Attendance.count }, 1 do
      post toggle_participant_list_attendance_path(@list),
           params: { schedule_entry_recording_id: @session.id, participant_recording_id: @participant.id }
    end

    # Et un retour de séance se crée, sur la sous-page de l'outil (ISC-842).
    assert_difference -> { SessionFeedback.count }, 1 do
      post participant_list_session_feedbacks_path(@list),
           params: { schedule_entry_recording_id: @session.id, session_feedback: { rating: 5, comment: "Super." } }
    end
  end

  # « Fermer Academy » (décision Michael du 2026-10-05) : une session Academy
  # n'est plus lisible par le reste du hub — exception à #1170. Le non-invité
  # tombe en 404, en lecture comme en écriture.
  test "un non-membre d'une formation invite_only ne la lit pas, ni n'y écrit" do
    assert_equal "invite_only", @activity.access
    sign_in_as users(:two)
    post switch_hub_path(@hub)

    get participant_list_path(@list)
    assert_response :not_found
    assert_not @activity.writable_by?(users(:two))
  end

  test "isolation de hub : la formation d'un autre hub est introuvable" do
    other_hub = hubs(:catalunya)
    foreign = Project.create!(hub: other_hub, name: "Formation Catalane", kind: "academy", creator: @user)
    foreign.project_memberships.create!(user: @user)
    foreign_list = foreign.participant_list_root(creator: @user)

    # Session sur le hub Wallonie : la formation catalane ne s'ouvre pas.
    get participant_list_path(foreign_list)
    assert_response :not_found
  end
end

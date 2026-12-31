require "test_helper"

# T5 Réunions — le panneau Actions par l'ÉCRAN : présence dans les trois états
# (carte de sidebar pendant, tri après, discret avant — ISC-813/D1), CRUD
# ouvert à tous ceux qui ont accès (D2), « réglé en séance » en POST/DELETE nus
# (204 + diffusion), et la PROMOTION (ISC-814) : modale bornée aux projets du
# promoteur — bornée AU SERVEUR, un POST forgé vers un projet fermé est un 403.
# La preuve du live est comptée par `assert_broadcasts` sur le flux :actions.
class MeetingActionsWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)      # admin du hub
    @lecteur = users(:two)   # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
  end

  def action_stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :actions ])

  def target_project(name: "Pépinière-école", access: "all_access", membres: [])
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @organizer, access: access)
    membres.each { |u| project.project_memberships.create!(user: u) }
    todoset = project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer).root_recording
    list = Recording.compose!(bucket: project, creator: @organizer, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ project, list ]
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── La section dans les trois états ─────────────────────────────────────────

  # ── CRUD ouvert à tous ceux qui ont accès (D2) ──────────────────────────────

  test "un simple membre crée, édite, attribue et supprime — chaque geste diffuse" do
    sign_in @lecteur

    assert_broadcasts action_stream, 1 do
      post schedule_entry_meeting_actions_path(@recording),
           params: { meeting_action: { body: "Demander un second devis", owner_id: @organizer.id } },
           as: :turbo_stream
    end
    assert_response :success
    action = @entry.meeting_actions.sole
    assert_equal @lecteur, action.created_by
    assert_equal @organizer, action.owner
    # La réponse rejoue la liste ET remet le formulaire à neuf.
    assert_match "meeting_actions_stream_schedule_entry_#{@entry.id}", response.body
    assert_match "meeting_actions_form_schedule_entry_#{@entry.id}", response.body

    assert_broadcasts action_stream, 1 do
      patch schedule_entry_meeting_action_path(@recording, action),
            params: { meeting_action: { body: "Demander DEUX devis", owner_id: "" } },
            as: :turbo_stream
    end
    assert_response :success
    assert_equal "Demander DEUX devis", action.reload.body
    assert_nil action.owner_id

    assert_broadcasts action_stream, 1 do
      delete schedule_entry_meeting_action_path(@recording, action), as: :turbo_stream
    end
    assert_response :success
    assert_not MeetingAction.exists?(action.id)
  end

  test "2026-11-11 — le formulaire propose les projets de l'auteur, la tâche naît dans le projet choisi sans liste" do
    project, _list = target_project(membres: [ @lecteur ])
    sign_in @lecteur

    post schedule_entry_meeting_actions_path(@recording),
         params: { meeting_action: { body: "Commander les tuteurs", target_project_id: project.id } },
         as: :turbo_stream
    assert_response :success
    todo = @entry.meeting_actions.sole.todo_recording
    assert_equal project, todo.bucket
    assert todo.parent.recordable.loose
  end

  test "2026-11-11 — un projet forgé hors d'accès rejoue le formulaire en 422" do
    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @organizer, access: "invite_only")
    closed.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    sign_in @lecteur

    post schedule_entry_meeting_actions_path(@recording),
         params: { meeting_action: { body: "Forgé", target_project_id: closed.id } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_empty @entry.meeting_actions
  end

  # Retour Michael (2026-10-13) — au tri, on VOIT qui porte l'action, et
  # l'édition l'assigne à une ou plusieurs personnes.
  test "au tri, l'édition assigne plusieurs personnes et la ligne les montre" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    action = @entry.meeting_actions.create!(body: "Mettre à jour l'article web", created_by: @organizer)
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
    sign_in @organizer

    get edit_schedule_entry_meeting_action_path(@recording, action)
    assert_select "[data-testid=meeting-action-edit-assignees] [data-testid=meeting-action-edit-assignee-field]"

    assert_broadcasts action_stream, 1 do
      patch schedule_entry_meeting_action_path(@recording, action),
            params: { meeting_action: { body: action.body, assignee_ids: [ "", @lecteur.id, @organizer.id ] } },
            as: :turbo_stream
    end
    assert_response :success
    assert_equal [ @lecteur.id, @organizer.id ].sort, action.reload.todo_recording.recordable.assignee_ids.sort
    assert_equal @lecteur, action.owner

    # Le champ caché seul : on retire tout le monde.
    patch schedule_entry_meeting_action_path(@recording, action),
          params: { meeting_action: { body: action.body, assignee_ids: [ "" ] } }, as: :turbo_stream
    assert_empty action.reload.todo_recording.recordable.assignee_ids
  end

  test "une création vide rejoue le formulaire en 422, la liste ne bouge pas" do
    sign_in @lecteur
    post schedule_entry_meeting_actions_path(@recording),
         params: { meeting_action: { body: "" } }, as: :turbo_stream
    assert_response :unprocessable_content
    assert_match "meeting-actions-form-errors", response.body
    assert_equal 0, @entry.meeting_actions.count
  end

  test "réglé en séance : POST coche (204 + diffusion), DELETE décoche" do
    action = @entry.meeting_actions.create!(body: "Recompter la caisse", created_by: @organizer)
    sign_in @lecteur

    assert_broadcasts action_stream, 1 do
      post done_inline_schedule_entry_meeting_action_path(@recording, action)
    end
    assert_response :no_content
    assert action.reload.done_inline?

    assert_broadcasts action_stream, 1 do
      delete done_inline_schedule_entry_meeting_action_path(@recording, action)
    end
    assert_response :no_content
    assert_not action.reload.done_inline?
  end

  # #1170 — L'ÉVÉNEMENT N'EST PLUS INVISIBLE, ET C'EST VOULU (« pas de projet
  # secret », 2026-09-09). Ce que ce banc garde désormais : on n'y ÉCRIT PAS.
  # `MeetingAction` inclut `ProjectWriteGuarded`, donc le refus est un 403 franc,
  # posé au modèle — pas un 404 qui mentirait sur une réunion qu'on vient de lire.
  test "hors du projet, on ne crée aucune action sur une réunion (403)" do
    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @organizer, access: "invite_only")
    closed.project_memberships.create!(user: @organizer)
    recording = write_as(@organizer) do
      schedule = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
      Recording.compose!(bucket: closed, creator: @organizer, parent: schedule,
        recordable: ScheduleEntry.new(starts_at: 3.days.from_now), title: "Réunion fermée")
    end

    sign_in @lecteur
    assert_no_difference -> { MeetingAction.count } do
      post schedule_entry_meeting_actions_path(recording), params: { meeting_action: { body: "Forgée" } }, as: :turbo_stream
    end
    assert_response :forbidden
    assert_not closed.writable_by?(@lecteur)
  end

  # ── La promotion (ISC-814) ──────────────────────────────────────────────────

  test "la modale ne liste que les projets du promoteur, l'échéance est VIDE, l'assigné suit le porteur" do
    _target, list = target_project
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    action = @entry.meeting_actions.create!(body: "Lancer l'appel aux membres", created_by: @organizer, owner: @lecteur)
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)

    sign_in @lecteur
    get promotion_schedule_entry_meeting_action_path(@recording, action)
    assert_response :success

    assert_select "[data-testid=meeting-actions-promote-modal]" do
      assert_select "[data-testid=promote-recap]", text: "Lancer l'appel aux membres"
      # ISC-1453 — groupé PAR PROJET dans le HTML même : l'<optgroup> porte le
      # projet, l'option la liste. Lisible sans JavaScript, et c'est ce que
      # `select-search` lit pour bâtir sa liste cherchable.
      assert_select "[data-testid=promote-project] optgroup[label='Pépinière-école'] option[value='#{list.id}']", text: "Aménagements"
      assert_select "[data-testid=promote-project-picker][data-controller~=select-search][data-select-search-group-search-value=true]"
      # Borné : le projet invite_only hors adhésion n'apparaît PAS.
      assert_select "[data-testid=promote-project] option[value='#{closed_list.id}']", count: 0
      # ISC-1454 — le pli « Créer une liste dans un projet… », avec les deux
      # champs, et un select des projets où le lecteur ÉCRIT et qui ont To-dos.
      assert_select "[data-testid=promote-new-list-toggle]", text: "Créer une liste dans un projet…"
      assert_select "[data-testid=promote-new-list-project] option[value='#{list.bucket_id}']", text: "Pépinière-école"
      assert_select "[data-testid=promote-new-list-project] option[value='#{closed_list.bucket_id}']", count: 0
      # Coordination n'a pas l'outil To-dos : aucune liste ne peut y naître.
      assert_select "[data-testid=promote-new-list-project] option[value='#{@project.id}']", count: 0
      assert_select "input[name='new_todolist[name]'][data-testid=promote-new-list-name]"
      # « Pour quand ? » : VIDE, jamais pré-rempli.
      assert_select "[data-testid=promote-due]:not([value])"
      # L'assigné par défaut = le porteur de l'action.
      assert_select "[data-testid=promote-assignee] option[selected][value='#{@lecteur.id}']"
    end
  end

  test "promouvoir crée un vrai to-do, vide la modale, et la ligne pointe vers lui" do
    target, list = target_project
    action = @entry.meeting_actions.create!(body: "Lancer l'appel aux membres", created_by: @organizer, owner: @lecteur)

    sign_in @lecteur
    assert_difference -> { Todo.count } => 1 do
      assert_broadcasts action_stream, 1 do
        post promote_schedule_entry_meeting_action_path(@recording, action),
             params: { todolist_recording_id: list.id, assignee_id: @lecteur.id, due_on: "" },
             as: :turbo_stream
      end
    end
    assert_response :success
    # La frame de la modale est vidée — le <dialog> quitte l'écran.
    assert_match "meeting_actions_promote_schedule_entry_#{@entry.id}", response.body

    action.reload
    assert action.promoted?
    todo_recording = action.todo_recording
    assert_equal target, todo_recording.bucket
    assert_equal "Lancer l'appel aux membres", todo_recording.title
    assert_nil todo_recording.recordable.due_on, "échéance vide par défaut"

    # La ligne rendue pointe vers le to-do, le bouton de promotion a disparu.
  end

  test "un POST forgé vers un projet hors accès est un 403 — la borne est serveur, pas écran" do
    _closed, closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    action = @entry.meeting_actions.create!(body: "Lancer l'appel", created_by: @organizer)

    sign_in @lecteur
    assert_no_difference -> { Todo.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { todolist_recording_id: closed_list.id }, as: :turbo_stream
    end
    assert_response :forbidden
    assert_not action.reload.promoted?
  end

  # ISC-1055 (#1167) — CE TEST DISAIT L'INVERSE, et c'est le produit qui a
  # changé, pas le test qui avait tort. « Déjà promue » était un conflit tant
  # que la promotion était une NAISSANCE ; depuis que la tâche naît avec
  # l'action, le même geste est un RANGEMENT — et il doit pouvoir se rejouer
  # autant de fois qu'on change d'avis pendant la réunion.
  test "une action qui a déjà sa tâche est RANGÉE, pas re-créée" do
    target, list = target_project
    _other, other_list = target_project(name: "Academy")
    action = @entry.meeting_actions.create!(body: "Lancer l'appel", created_by: @organizer)
    Current.user = @organizer
    action.promote!(by: @organizer, todolist_recording_id: list.id)
    Current.user = nil
    todo_recording = action.todo_recording

    sign_in @lecteur
    assert_no_difference -> { Todo.count }, "on déplace la tâche, on n'en crée pas une seconde" do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { todolist_recording_id: other_list.id }, as: :turbo_stream
    end
    assert_response :success
    assert_equal todo_recording.id, action.reload.todo_recording_id
    assert_equal other_list.id, todo_recording.reload.parent_id
    assert_equal other_list.bucket_id, todo_recording.bucket_id
    assert_not_equal target.id, todo_recording.bucket_id
  end

  # ── ISC-1453→1456 (CA du 2026-09-21) — une liste neuve depuis la modale ────

  # Une action NÉE avec sa tâche (le projet de la réunion a To-dos), rangée par
  # le lecteur : le décor des quatre tests qui suivent.
  def action_nee!
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    Current.user = @organizer
    action = @entry.meeting_actions.create!(body: "Lancer l'appel aux membres", created_by: @organizer)
    Current.user = nil
    assert action.promoted?, "décor : la tâche est née avec l'action"
    action
  end

  test "ISC-1454 — un nom de liste renseigné crée la liste dans le projet choisi ET y range la tâche, en un POST" do
    target, existing_list = target_project
    action = action_nee!
    todo_recording = action.todo_recording

    sign_in @lecteur
    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 0 do
      assert_broadcasts action_stream, 1 do
        post promote_schedule_entry_meeting_action_path(@recording, action),
             params: { todolist_recording_id: existing_list.id,
                       new_todolist: { project_id: target.id, name: "  Rentrée   2026 " } },
             as: :turbo_stream
      end
    end
    assert_response :success
    assert_match "meeting_actions_promote_schedule_entry_#{@entry.id}", response.body

    new_list = todo_recording.reload.parent
    assert_equal "Rentrée 2026", new_list.title, "le nom est normalisé, la liste neuve prime sur le select"
    assert_equal "Todolist", new_list.recordable_type
    assert_equal target.id, new_list.bucket_id
    assert_equal target.id, todo_recording.bucket_id
    assert_equal @lecteur, new_list.creator
    assert_not_equal existing_list.id, new_list.id
    # La liste neuve est une liste ORDINAIRE du todoset : offerte au prochain
    # rangement, et « Aujourd'hui dans … » la nomme.
    get promotion_schedule_entry_meeting_action_path(@recording, action)
    assert_select "[data-testid=promote-current-location]", text: "Aujourd'hui dans Pépinière-école · Rentrée 2026."
    assert_select "[data-testid=promote-project] optgroup[label='Pépinière-école'] option[value='#{new_list.id}'][selected]", text: "Rentrée 2026"
  end

  test "ISC-1454 — sans tâche née (projet de réunion sans To-dos), la liste neuve accueille la tâche composée" do
    target, _list = target_project
    action = @entry.meeting_actions.create!(body: "Lancer l'appel", created_by: @organizer, owner: @lecteur)
    assert_not action.promoted?

    sign_in @lecteur
    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 1 do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { new_todolist: { project_id: target.id, name: "Après le CA" }, assignee_id: @lecteur.id, due_on: "" },
           as: :turbo_stream
    end
    assert_response :success
    todo_recording = action.reload.todo_recording
    assert_equal "Après le CA", todo_recording.parent.title
    assert_equal target.id, todo_recording.bucket_id
    assert_equal [ @lecteur.id ], todo_recording.recordable.assignee_ids
  end

  test "ISC-1455 — la garde est au modèle : projet fermé → 403, projet sans To-dos → 422, et aucune liste ne naît" do
    closed, _closed_list = target_project(name: "Comité restreint", access: "invite_only", membres: [ @organizer ])
    without_todos = Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @organizer, access: "all_access")
    action = action_nee!
    origin_list = action.todo_recording.parent_id

    sign_in @lecteur
    assert_no_difference -> { Todolist.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { new_todolist: { project_id: closed.id, name: "Forgée" } }, as: :turbo_stream
    end
    assert_response :forbidden
    assert_equal origin_list, action.todo_recording.reload.parent_id, "la tâche n'a pas bougé"

    assert_no_difference -> { Todolist.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { new_todolist: { project_id: without_todos.id, name: "Forgée" } }, as: :turbo_stream
    end
    assert_response :unprocessable_content
    assert_equal origin_list, action.todo_recording.reload.parent_id
  end

  test "ISC-1456 — un POST nu avec le seul select range comme avant ; un nom vide ne crée rien" do
    _target, list = target_project
    action = action_nee!
    todo_recording = action.todo_recording

    sign_in @lecteur
    assert_no_difference -> { Todolist.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { todolist_recording_id: list.id }
    end
    assert_response :success
    assert_equal list.id, todo_recording.reload.parent_id

    # Le pli ouvert puis abandonné (projet choisi, nom laissé vide) : c'est le
    # select qui compte, et rien ne naît.
    _other, other_list = target_project(name: "Academy")
    assert_no_difference -> { Todolist.count } do
      post promote_schedule_entry_meeting_action_path(@recording, action),
           params: { todolist_recording_id: other_list.id, new_todolist: { project_id: list.bucket_id, name: "   " } }
    end
    assert_response :success
    assert_equal other_list.id, todo_recording.reload.parent_id
  end
end

require "test_helper"

# Parité interface ↔ API — domaine « reunions ». Chaque geste de l'écran des
# événements/réunions qui n'avait pas d'équivalent par jeton est prouvé ici :
# le cas nominal (l'effet en BASE, pas seulement le code HTTP) et au moins un
# refus (scope, organisateur, accès projet, 404). Les gestes empruntent la MÊME
# méthode de modèle (ou du concern `ScheduleEntryComposition`) que l'écran : ce
# banc ne re-teste pas leur logique fine, déjà couverte côté web et modèle, il
# tient que la porte API existe et traduit les refus.
class ApiParityMeetingsTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @organizer = users(:one)      # admin de wallonie, organisateur
    @reader = users(:two)   # membre simple de wallonie
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @reader ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 11)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @reader.id ])
    @auth_organizer = request_headers(@organizer)
    @auth_reader = request_headers(@reader)
  end

  def request_headers(user, **opts)
    token = ApiToken.create!(user: user, hub: @hub, name: "cli-#{SecureRandom.hex(3)}", **opts)
    { "Authorization" => "Bearer #{token.raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}"
  def code = JSON.parse(response.body).dig("error", "code")

  # Un projet où l'on ne peut PAS écrire : invite_only, le lecteur n'y est pas.
  def closed_project
    Project.create!(hub: @hub, name: "Comptabilité", kind: "circle", creator: @organizer, access: "invite_only")
  end

  # ── Le composer riche : créer, éditer, supprimer ────────────────────────────

  test "POST schedule_entries compose un événement complet sous le calendrier" do
    post "/api/v1/recordings/#{@schedule.id}/schedule_entries", headers: @auth_organizer, as: :json,
         params: { schedule_entry: { title: "Chantier participatif", starts_at: "2026-11-07T09:00",
                                     ends_at: "2026-11-07T17:00", location: "Serre nord",
                                     participant_ids: [ @reader.id ], organizer_ids: [ @organizer.id ] } }
    assert_response :created

    recording = Recording.find(JSON.parse(response.body).dig("recording", "id"))
    entry = recording.recordable
    assert_equal "Chantier participatif", recording.title
    # Calendrier unique (2026-12-15) : posé sous le calendrier d'un projet, il atterrit dans l'Agenda du hub.
    assert recording.bucket.hq?
    assert_equal recording.bucket.schedule_root!(creator: @organizer).id, recording.parent_id
    assert_equal "Serre nord", entry.location
    # 2026-10-21 — l'organisateur rejoint les participants d'office.
    assert_equal [ @reader.id, @organizer.id ].sort, entry.participants.map(&:id).sort
    assert entry.organized_by?(@organizer)
    assert entry.meeting_mode?, "le mode réunion est le défaut, comme à l'écran"
  end

  test "POST schedule_entries : sans scope projecto 403, calendrier d'un autre hub 404" do
    post "/api/v1/recordings/#{@schedule.id}/schedule_entries", headers: request_headers(@organizer, scopes: [ "academio" ]),
         as: :json, params: { schedule_entry: { title: "X", starts_at: "2026-11-07T09:00" } }
    assert_response :forbidden
    assert_equal "insufficient_scope", code

    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Barcelona", kind: "circle", creator: @organizer)
    calendar = elsewhere.install_tool!(kind: "schedule", name: "Calendari", creator: @organizer).root_recording
    assert_no_difference -> { ScheduleEntry.count } do
      post "/api/v1/recordings/#{calendar.id}/schedule_entries", headers: @auth_organizer, as: :json,
           params: { schedule_entry: { title: "Fuite", starts_at: "2026-11-07T09:00" } }
    end
    assert_response :not_found
  end

  test "PATCH schedule_entry réécrit l'événement comme le formulaire" do
    patch "#{base}/schedule_entry", headers: @auth_organizer, as: :json,
          params: { schedule_entry: { title: "Semisto Day — hiver", starts_at: "2026-12-05T09:00",
                                      ends_at: "2026-12-05T17:00", location: "Grange" } }
    assert_response :success
    assert_equal "Semisto Day — hiver", @recording.reload.title
    assert_equal "Grange", @entry.reload.location
    assert_equal Time.zone.parse("2026-12-05T09:00"), @entry.starts_at
  end

  test "PATCH schedule_entry est PARTIEL : un seul champ envoyé, les autres restent" do
    @entry.update!(location: "Serre nord", all_day: false)
    before = [ @entry.starts_at, @entry.ends_at ]

    patch "#{base}/schedule_entry", headers: @auth_organizer, as: :json,
          params: { schedule_entry: { location: "Grange" } }
    assert_response :success
    @entry.reload
    assert_equal "Grange", @entry.location
    assert_equal before, [ @entry.starts_at, @entry.ends_at ]
    assert_not @entry.all_day
    assert_equal "Semisto Day — automne", @recording.reload.title
  end

  test "PATCH schedule_entry recurring_scope=all renomme la SÉRIE" do
    series = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 7, 6, 10),
                                                              recurrence: "weekly", recurrence_role: "series"),
                                title: "Point hebdo")
    patch "/api/v1/recordings/#{series.id}/schedule_entry", headers: @auth_organizer, as: :json,
          params: { recurring_scope: "all",
                    schedule_entry: { title: "Point hebdo (renommé)", starts_at: "2026-07-06T10:00" } }
    assert_response :success
    assert_equal "Point hebdo (renommé)", series.reload.title
  end

  test "PATCH schedule_entry vers un projet fermé : 404, et rien n'est écrit" do
    patch "#{base}/schedule_entry", headers: @auth_reader, as: :json,
          params: { target_project_id: closed_project.id,
                    schedule_entry: { title: "Déménagé", starts_at: "2026-12-05T09:00", location: "Ailleurs" } }
    assert_response :not_found
    assert_equal "Semisto Day — automne", @recording.reload.title
    assert_nil @entry.reload.location
  end

  test "DELETE schedule_entry met l'événement à la corbeille ; recurring_scope=all emporte la série" do
    delete "#{base}/schedule_entry", headers: @auth_organizer
    assert_response :no_content
    assert_equal "trashed", @recording.reload.status

    series = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                recordable: ScheduleEntry.new(starts_at: Time.utc(2026, 7, 6, 10),
                                                              recurrence: "weekly", recurrence_role: "series"),
                                title: "Point hebdo")
    delete "/api/v1/recordings/#{series.id}/schedule_entry", headers: @auth_organizer, params: { recurring_scope: "all" }
    assert_response :no_content
    assert_equal "trashed", series.reload.status
  end

  test "DELETE schedule_entry d'un autre hub : 404" do
    token_elsewhere = ApiToken.create!(user: @organizer, hub: hubs(:catalunya), name: "cli-bcn")
    delete "#{base}/schedule_entry", headers: { "Authorization" => "Bearer #{token_elsewhere.raw_token}" }
    assert_response :not_found
    assert_equal "active", @recording.reload.status
  end

  # ── « Terminer ce point » ──────────────────────────────────────────────────

  def agenda!
    Current.user = @organizer
    @weather = @entry.agenda_items.create!(kind: "point", title: "Météo", duration_minutes: 15, position: 0)
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget", duration_minutes: 15, position: 1)
    Current.user = nil
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@weather, @organizer)
  end

  test "POST current_agenda_item/finish marque le point traité et avance au suivant" do
    agenda!
    post "#{base}/current_agenda_item/finish", headers: @auth_organizer
    assert_response :success
    assert_not_nil @weather.reload.covered_at
    assert_equal @budget.id, @entry.reload.current_agenda_item_id
    assert_equal @budget.id, JSON.parse(response.body).dig("current_agenda_item", "current_agenda_item_id")
  end

  test "POST current_agenda_item/finish : un non-organisateur est refusé 403 organizers_only" do
    agenda!
    post "#{base}/current_agenda_item/finish", headers: @auth_reader
    assert_response :forbidden
    assert_equal "organizers_only", code
    assert_nil @weather.reload.covered_at
  end

  # ── La modale de détail d'une action, et la liste neuve ─────────────────────

  def action_with_task!
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    action = @entry.meeting_actions.create!(body: "Demander un second devis", created_by: @organizer)
    assert action.reload.todo_recording_id, "prérequis : la tâche naît avec l'action"
    action
  end

  def action_without_task!
    @entry.meeting_actions.create!(body: "Sans outil To-dos", created_by: @organizer)
  end

  test "PATCH meeting_actions/{id}/description écrit les notes de la tâche, l'origine gardée" do
    action = action_with_task!
    patch "#{base}/meeting_actions/#{action.id}/description", headers: @auth_reader,
          params: { description: "<p>Comparer avec le devis de juin</p>" }
    assert_response :success
    notes = action.todo_recording.recordable.reload.notes.to_plain_text
    assert_includes notes, "Comparer avec le devis de juin"
    assert_includes JSON.parse(response.body)["description_html"], "Comparer avec le devis de juin"
  end

  test "PATCH meeting_actions/{id}/description sans tâche née : 422 no_todo" do
    action = action_without_task!
    patch "#{base}/meeting_actions/#{action.id}/description", headers: @auth_reader,
          params: { description: "<p>Rien</p>" }
    assert_response :unprocessable_content
    assert_equal "no_todo", code
  end

  test "POST subtasks compose une sous-tâche ; PATCH subtasks/{id} la coche puis la décoche" do
    action = action_with_task!
    post "#{base}/meeting_actions/#{action.id}/subtasks", headers: @auth_reader, params: { title: "Appeler Mohammad" }
    assert_response :created
    under_id = JSON.parse(response.body).dig("subtask", "recording_id")
    under = Recording.find(under_id)
    assert_equal action.todo_recording_id, under.parent_id
    assert_equal "Appeler Mohammad", under.title

    patch "#{base}/meeting_actions/#{action.id}/subtasks/#{under_id}", headers: @auth_reader
    assert_response :success
    assert under.recordable.reload.completed?

    patch "#{base}/meeting_actions/#{action.id}/subtasks/#{under_id}", headers: @auth_reader
    assert_not under.recordable.reload.completed?
  end

  test "subtasks : titre vide 422, sous-tâche étrangère 404" do
    action = action_with_task!
    assert_no_difference -> { Todo.count } do
      post "#{base}/meeting_actions/#{action.id}/subtasks", headers: @auth_reader, params: { title: "   " }
    end
    assert_response :unprocessable_content
    assert_equal "title_missing", code

    # Une tâche qui n'est pas un enfant de CETTE tâche ne se coche pas d'ici.
    patch "#{base}/meeting_actions/#{action.id}/subtasks/#{action.todo_recording_id}", headers: @auth_reader
    assert_response :not_found
    assert_not action.todo_recording.recordable.reload.completed?
  end

  test "POST new_todolist fait naître la liste dans le projet choisi et y range la tâche" do
    action = action_with_task!
    target = Project.create!(hub: @hub, name: "Pépinière-école", kind: "circle", creator: @organizer)
    target.project_memberships.create!(user: @reader)
    target.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)

    post "#{base}/meeting_actions/#{action.id}/new_todolist", headers: @auth_reader,
         params: { project_id: target.id, name: "Aménagements" }
    assert_response :created
    list = Recording.find(JSON.parse(response.body)["todolist_recording_id"])
    assert_equal "Aménagements", list.title
    assert_equal target.id, list.bucket_id
    assert_equal list.id, action.reload.todo_recording.parent_id
  end

  test "POST new_todolist vers un projet fermé : 403 project_off_limits, aucune liste" do
    action = action_with_task!
    closed = closed_project
    closed.install_tool!(kind: "todoset", name: "To-dos", creator: @organizer)
    assert_no_difference -> { Todolist.count } do
      post "#{base}/meeting_actions/#{action.id}/new_todolist", headers: @auth_reader,
           params: { project_id: closed.id, name: "Intrusion" }
    end
    assert_response :forbidden
    assert_equal "project_off_limits", code
  end

  # ── « Tout reprendre » ─────────────────────────────────────────────────────

  def editions_recurrentes!
    type = @hub.meeting_types.create!(name: "Semisto Day")
    june = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                              recordable: ScheduleEntry.new(starts_at: 90.days.ago, meeting_type: type),
                              title: "Semisto Day — été").recordable
    @entry.update!(meeting_type: type)
    june
  end

  test "POST last_time/carry_all reprend toutes les actions ouvertes, idempotent" do
    june = editions_recurrentes!
    open = 2.times.map { |i| june.meeting_actions.create!(body: "Ouverte #{i}", created_by: @organizer) }
    june.meeting_actions.create!(body: "Soldée", created_by: @organizer).settle!

    post "#{base}/last_time/carry_all", headers: @auth_reader
    assert_response :created
    assert_equal 2, JSON.parse(response.body)["meeting_actions"].size
    assert_equal open.map(&:id).sort, @entry.meeting_actions.reload.map(&:carried_from_id).compact.sort

    post "#{base}/last_time/carry_all", headers: @auth_reader
    assert_response :created
    assert_empty JSON.parse(response.body)["meeting_actions"]
    assert_equal 2, @entry.meeting_actions.reload.count
  end

  test "POST last_time/carry_all sans édition précédente : 404" do
    post "#{base}/last_time/carry_all", headers: @auth_reader
    assert_response :not_found
  end

  # ── Le compte rendu écrit à la main ────────────────────────────────────────

  test "PATCH minutes écrit le compte rendu à la main (ouvert à qui voit l'événement)" do
    patch "#{base}/minutes", headers: @auth_reader, params: { minutes: "<p>Le cursus est lancé</p>" }
    assert_response :success
    assert @entry.reload.minutes?
    assert_includes @entry.minutes.to_plain_text, "Le cursus est lancé"
  end

  test "PATCH minutes : clé absente 400, événement hors mode réunion 422 not_a_meeting" do
    patch "#{base}/minutes", headers: @auth_reader
    assert_response :bad_request
    assert_equal "param_missing", code

    @entry.update!(meeting_mode: false)
    patch "#{base}/minutes", headers: @auth_reader, params: { minutes: "<p>X</p>" }
    assert_response :unprocessable_content
    assert_equal "not_a_meeting", code
    assert_not @entry.reload.minutes?
  end

  # ── La page riche ──────────────────────────────────────────────────────────

  test "POST page fait naître la page (201), puis la rend sans la doubler (200)" do
    post "#{base}/page", headers: @auth_reader, params: { body: "<p>Programme</p>" }
    assert_response :created
    page = @entry.reload.page
    assert page, "un Document enfant de l'événement"
    assert_equal "Page : Semisto Day — automne", page.recording.title
    assert_equal @recording.id, page.recording.parent_id

    assert_no_difference -> { Document.count } do
      post "#{base}/page", headers: @auth_reader, params: { title: "Autre" }
    end
    assert_response :success
    assert_equal page.recording.id, JSON.parse(response.body).dig("recording", "id")
  end

  test "POST page d'un événement hors du hub du jeton : 404" do
    token_elsewhere = ApiToken.create!(user: @organizer, hub: hubs(:catalunya), name: "cli-bcn")
    assert_no_difference -> { Document.count } do
      post "#{base}/page", headers: { "Authorization" => "Bearer #{token_elsewhere.raw_token}" }
    end
    assert_response :not_found
  end

  # ── Regénérer le résumé ────────────────────────────────────────────────────

  test "POST recap_summary enfile le job de Nova (organisateur, compte rendu présent)" do
    @entry.update!(minutes: "<p>Le cursus est lancé</p>")
    assert_enqueued_with(job: MeetingRecapSummaryJob, args: [ @entry.id, @organizer.id ]) do
      post "#{base}/recap_summary", headers: @auth_organizer
    end
    assert_response :accepted
  end

  test "POST recap_summary : non-organisateur 403, sans compte rendu 409" do
    @entry.update!(minutes: "<p>Le cursus est lancé</p>")
    assert_no_enqueued_jobs(only: MeetingRecapSummaryJob) do
      post "#{base}/recap_summary", headers: @auth_reader
    end
    assert_response :forbidden
    assert_equal "organizers_only", code

    @entry.update!(minutes: "")
    post "#{base}/recap_summary", headers: @auth_organizer
    assert_response :conflict
    assert_equal "no_minutes", code
  end

  # ── Le transcript : personne extérieure, relance ───────────────────────────

  def transcript_json!
    MeetingTranscript.drop_json!(entry: @entry, by: @organizer, contenu: [
      { "speaker" => "speaker_0", "text" => "On attaque la parcelle sud." },
      { "speaker" => "speaker_1", "text" => "Le devis est arrivé." }
    ])
  end

  test "POST transcript/contact crée la personne extérieure et lui attribue la voix" do
    voice = transcript_json!.speakers.second
    assert_difference -> { @hub.contacts.people.count }, 1 do
      post "#{base}/transcript/contact", headers: @auth_reader,
           params: { speaker_id: voice.id, full_name: "Coralie Haddadi" }
    end
    assert_response :success
    contact = @hub.contacts.people.find_by(first_name: "Coralie")
    assert_equal contact.id, voice.reload.contact_id
    assert_equal contact.id, JSON.parse(response.body).dig("contact", "id")
  end

  test "POST transcript/contact : nom vide 422, voix inconnue 404" do
    voice = transcript_json!.speakers.first
    assert_no_difference -> { Contact.count } do
      post "#{base}/transcript/contact", headers: @auth_reader, params: { speaker_id: voice.id, full_name: " " }
    end
    assert_response :unprocessable_content
    assert_equal "name_missing", code

    post "#{base}/transcript/contact", headers: @auth_reader, params: { speaker_id: 0, full_name: "Coralie" }
    assert_response :not_found
    assert_equal "speaker_not_found", code
  end

  test "POST transcript/retry remet la transcription en attente et enfile le job" do
    transcript = MeetingTranscript.drop_audio!(
      entry: @entry, by: @organizer,
      fichier: Rack::Test::UploadedFile.new(Rails.root.join("test/fixtures/files/voice-note.webm"), "audio/webm")
    )
    transcript.update!(status: "failed", error_code: "pipeline_absent")

    assert_enqueued_with(job: TranscriptionJob, args: [ transcript.id ]) do
      post "#{base}/transcript/retry", headers: @auth_reader
    end
    assert_response :accepted
    transcript.reload
    assert_equal "pending", transcript.status
    assert_nil transcript.error_code
  end

  test "POST transcript/retry d'un transcript déposé sans audio : 422 no_audio" do
    transcript_json!
    assert_no_enqueued_jobs(only: TranscriptionJob) do
      post "#{base}/transcript/retry", headers: @auth_reader
    end
    assert_response :unprocessable_content
    assert_equal "no_audio", code
    assert_equal "ready", @entry.meeting_transcript.reload.status
  end
end

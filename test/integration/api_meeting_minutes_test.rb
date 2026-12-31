require "test_helper"

# T8 Réunions (ISC-815/831/832/822) — le COMPTE RENDU et les ACTIONS OUBLIÉES
# PAR L'API, via le recording de l'événement (patron AgendaItem).
#
# Le point du banc : l'API ne contourne aucune garde, elle les TRADUIT. Un
# porteur de jeton qui n'organise pas repart en 403 `organizers_only` ; une
# réunion pas terminée en 409 ; un compte rendu écrit à la main en 409
# `minutes_by_hand`, sauf acquittement `force`.
class ApiMeetingMinutesTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @lecteur.id ])
    @auth_organizer = { "Authorization" => "Bearer #{ApiToken.create!(user: @organizer, hub: @hub, name: 'cli-orga').raw_token}" }
    @auth_reader = { "Authorization" => "Bearer #{ApiToken.create!(user: @lecteur, hub: @hub, name: 'cli-lecteur').raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}"

  def finish!
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
  end

  # ── Demander la rédaction ──────────────────────────────────────────────────

  test "un organisateur demande le compte rendu par jeton : 202 et job en file" do
    finish!
    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @organizer.id ]) do
      post "#{base}/minutes", headers: @auth_organizer
    end
    assert_response :accepted
    assert_equal "queued", JSON.parse(response.body)["status"]
  end

  test "un participant qui n'organise pas demande le compte rendu par jeton" do
    finish!
    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @lecteur.id ]) do
      post "#{base}/minutes", headers: @auth_reader
    end
    assert_response :accepted
  end

  test "une seule rédaction par réunion : la serrure Solid Queue est posée sur l'événement" do
    assert_equal 1, MeetingMinutesJob.concurrency_limit
    assert_equal MeetingMinutesJob.new(@entry.id, @organizer.id).concurrency_key, MeetingMinutesJob.new(@entry.id, @lecteur.id).concurrency_key
    assert_not_equal MeetingMinutesJob.new(@entry.id, @organizer.id).concurrency_key, MeetingMinutesJob.new(@entry.id + 1, @organizer.id).concurrency_key
  end

  test "une demande déjà en file n'en enfile pas une seconde, un job en échec ne bloque pas" do
    finish!
    adapter = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    post "#{base}/minutes", headers: @auth_organizer
    assert_response :accepted
    post "#{base}/minutes", headers: @auth_reader
    assert_response :accepted
    jobs = SolidQueue::Job.where(class_name: "MeetingMinutesJob")
    assert_equal 1, jobs.count, "la seconde demande est servie par la rédaction déjà en file"

    SolidQueue::FailedExecution.create!(job: jobs.first, error: { exception_class: "RuntimeError", message: "panne", backtrace: [] })
    assert_not MeetingMinutesJob.pending_for?(@entry)
    post "#{base}/minutes", headers: @auth_organizer
    assert_equal 2, jobs.count
  ensure
    ActiveJob::Base.queue_adapter = adapter
  end

  test "au-delà de 5 demandes en 10 minutes : 429 nommé" do
    finish!
    MeetingMinutesJob::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    5.times do
      post "#{base}/minutes", headers: @auth_organizer
      assert_response :accepted
    end
    post "#{base}/minutes", headers: @auth_organizer
    assert_response :too_many_requests
    assert_equal "rate_limited", response.parsed_body.dig("error", "code")
    post "#{base}/minutes", headers: @auth_reader
    assert_response :accepted, "la limite est par personne"
  ensure
    MeetingMinutesJob::Cadence.backend = nil
  end

  test "un porteur de jeton qui n'organise ni ne participe repart en 403 organizers_only" do
    finish!
    @entry.designate_participants!([ @organizer.id ])
    assert_no_enqueued_jobs(only: MeetingMinutesJob) { post "#{base}/minutes", headers: @auth_reader }
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
  end

  test "une réunion pas terminée repart en 409" do
    post "#{base}/minutes", headers: @auth_organizer
    assert_response :conflict
    assert_equal "meeting_wrong_state", JSON.parse(response.body).dig("error", "code")
  end

  test "un compte rendu écrit à la main repart en 409 — force l'acquitte" do
    finish!
    @entry.update!(minutes: "<p>Écrit à la main.</p>")

    post "#{base}/minutes", headers: @auth_organizer
    assert_response :conflict
    assert_equal "minutes_by_hand", JSON.parse(response.body).dig("error", "code")

    assert_enqueued_with(job: MeetingMinutesJob) do
      post "#{base}/minutes", params: { force: true }, headers: @auth_organizer
    end
  end

  test "partager le compte rendu notifie les participants" do
    finish!
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>")

    assert_difference -> { Notification.where(kind: "meeting_minutes").count }, 1 do
      post "#{base}/minutes/share", headers: @auth_organizer
    end
    assert_response :no_content
  end

  # ── Lire le compte rendu avec l'événement ──────────────────────────────────

  test "l'événement dit qui a écrit son compte rendu, quand, et sous quel gabarit" do
    finish!
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>", template_title: "Compte rendu Semisto")

    get "#{base}", headers: @auth_reader
    event = JSON.parse(response.body).dig("recording", "event")
    assert event["minutes_written"]
    assert event["minutes_by_nova"]
    assert_equal "Compte rendu Semisto", event["minutes_template"]
    assert_not_nil event["minutes_written_at"]
  end

  test "un compte rendu retouché à la main n'est plus « de Nova »" do
    finish!
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>")
    @entry.update!(minutes: "<p>Trois chiffres, corrigés.</p>")

    get "#{base}", headers: @auth_reader
    event = JSON.parse(response.body).dig("recording", "event")
    assert event["minutes_written"]
    refute event["minutes_by_nova"]
  end

  # ── Les actions oubliées ───────────────────────────────────────────────────

  test "les suggestions se lisent, s'acceptent et s'écartent par jeton" do
    finish!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney", quote: "on rappelle lundi")
    other = @entry.meeting_action_suggestions.create!(body: "Prévenir les stagiaires")

    get "#{base}/meeting_action_suggestions", headers: @auth_reader
    list = JSON.parse(response.body)["meeting_action_suggestions"]
    assert_equal 2, list.size
    assert_equal "on rappelle lundi", list.first["quote"]

    assert_difference -> { @entry.meeting_actions.count }, 1 do
      post "#{base}/meeting_action_suggestions/#{suggestion.id}/accept", headers: @auth_reader
    end
    body = JSON.parse(response.body)
    assert_equal "accepted", body.dig("meeting_action_suggestion", "status")
    assert_equal @entry.meeting_actions.last.id, body["meeting_action_id"]
    assert_equal User.nova, @entry.meeting_actions.last.created_by

    post "#{base}/meeting_action_suggestions/#{suggestion.id}/accept", headers: @auth_reader
    assert_response :conflict
    assert_equal "already_resolved", JSON.parse(response.body).dig("error", "code")

    delete "#{base}/meeting_action_suggestions/#{other.id}", headers: @auth_reader
    assert_response :no_content
    assert other.reload.dismissed?
  end

  test "un événement d'un autre hub reste hors de portée du jeton" do
    other_hub = hubs(:catalunya)
    other_project = Project.create!(hub: other_hub, name: "Ailleurs", kind: "circle", creator: @organizer)
    other_schedule = other_project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    other_rec = Recording.compose!(bucket: other_project, creator: @organizer, parent: other_schedule,
                                   recordable: ScheduleEntry.new(starts_at: 1.day.ago), title: "Voisine")

    post "/api/v1/recordings/#{other_rec.id}/minutes", headers: @auth_organizer
    assert_response :not_found
  end
end

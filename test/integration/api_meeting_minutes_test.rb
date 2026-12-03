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
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
    @auth_orga = { "Authorization" => "Bearer #{ApiToken.create!(user: @orga, hub: @hub, name: 'cli-orga').raw_token}" }
    @auth_lecteur = { "Authorization" => "Bearer #{ApiToken.create!(user: @lecteur, hub: @hub, name: 'cli-lecteur').raw_token}" }
  end

  def base = "/api/v1/recordings/#{@recording.id}"

  def terminer!
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)
  end

  # ── Demander la rédaction ──────────────────────────────────────────────────

  test "un organisateur demande le compte rendu par jeton : 202 et job en file" do
    terminer!
    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @orga.id ]) do
      post "#{base}/minutes", headers: @auth_orga
    end
    assert_response :accepted
    assert_equal "queued", JSON.parse(response.body)["status"]
  end

  test "un participant qui n'organise pas demande le compte rendu par jeton" do
    terminer!
    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @lecteur.id ]) do
      post "#{base}/minutes", headers: @auth_lecteur
    end
    assert_response :accepted
  end

  test "une seule rédaction par réunion : la serrure Solid Queue est posée sur l'événement" do
    assert_equal 1, MeetingMinutesJob.concurrency_limit
    assert_equal MeetingMinutesJob.new(@entry.id, @orga.id).concurrency_key, MeetingMinutesJob.new(@entry.id, @lecteur.id).concurrency_key
    assert_not_equal MeetingMinutesJob.new(@entry.id, @orga.id).concurrency_key, MeetingMinutesJob.new(@entry.id + 1, @orga.id).concurrency_key
  end

  test "une demande déjà en file n'en enfile pas une seconde, un job en échec ne bloque pas" do
    terminer!
    adaptateur = ActiveJob::Base.queue_adapter
    ActiveJob::Base.queue_adapter = :solid_queue
    post "#{base}/minutes", headers: @auth_orga
    assert_response :accepted
    post "#{base}/minutes", headers: @auth_lecteur
    assert_response :accepted
    jobs = SolidQueue::Job.where(class_name: "MeetingMinutesJob")
    assert_equal 1, jobs.count, "la seconde demande est servie par la rédaction déjà en file"

    SolidQueue::FailedExecution.create!(job: jobs.first, error: { exception_class: "RuntimeError", message: "panne", backtrace: [] })
    assert_not MeetingMinutesJob.pending_for?(@entry)
    post "#{base}/minutes", headers: @auth_orga
    assert_equal 2, jobs.count
  ensure
    ActiveJob::Base.queue_adapter = adaptateur
  end

  test "au-delà de 5 demandes en 10 minutes : 429 nommé" do
    terminer!
    MeetingMinutesJob::Cadence.backend = ActiveSupport::Cache::MemoryStore.new
    5.times do
      post "#{base}/minutes", headers: @auth_orga
      assert_response :accepted
    end
    post "#{base}/minutes", headers: @auth_orga
    assert_response :too_many_requests
    assert_equal "rate_limited", response.parsed_body.dig("error", "code")
    post "#{base}/minutes", headers: @auth_lecteur
    assert_response :accepted, "la limite est par personne"
  ensure
    MeetingMinutesJob::Cadence.backend = nil
  end

  test "un porteur de jeton qui n'organise ni ne participe repart en 403 organizers_only" do
    terminer!
    @entry.designate_participants!([ @orga.id ])
    assert_no_enqueued_jobs(only: MeetingMinutesJob) { post "#{base}/minutes", headers: @auth_lecteur }
    assert_response :forbidden
    assert_equal "organizers_only", JSON.parse(response.body).dig("error", "code")
  end

  test "une réunion pas terminée repart en 409" do
    post "#{base}/minutes", headers: @auth_orga
    assert_response :conflict
    assert_equal "meeting_wrong_state", JSON.parse(response.body).dig("error", "code")
  end

  test "un compte rendu écrit à la main repart en 409 — force l'acquitte" do
    terminer!
    @entry.update!(minutes: "<p>Écrit à la main.</p>")

    post "#{base}/minutes", headers: @auth_orga
    assert_response :conflict
    assert_equal "minutes_by_hand", JSON.parse(response.body).dig("error", "code")

    assert_enqueued_with(job: MeetingMinutesJob) do
      post "#{base}/minutes", params: { force: true }, headers: @auth_orga
    end
  end

  test "partager le compte rendu notifie les participants" do
    terminer!
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>")

    assert_difference -> { Notification.where(kind: "meeting_minutes").count }, 1 do
      post "#{base}/minutes/share", headers: @auth_orga
    end
    assert_response :no_content
  end

  # ── Lire le compte rendu avec l'événement ──────────────────────────────────

  test "l'événement dit qui a écrit son compte rendu, quand, et sous quel gabarit" do
    terminer!
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>", template_title: "Compte rendu Semisto")

    get "#{base}", headers: @auth_lecteur
    event = JSON.parse(response.body).dig("recording", "event")
    assert event["minutes_written"]
    assert event["minutes_by_nova"]
    assert_equal "Compte rendu Semisto", event["minutes_template"]
    assert_not_nil event["minutes_written_at"]
  end

  test "un compte rendu retouché à la main n'est plus « de Nova »" do
    terminer!
    @entry.write_nova_minutes!("<p>Trois chiffres.</p>")
    @entry.update!(minutes: "<p>Trois chiffres, corrigés.</p>")

    get "#{base}", headers: @auth_lecteur
    event = JSON.parse(response.body).dig("recording", "event")
    assert event["minutes_written"]
    refute event["minutes_by_nova"]
  end

  # ── Les actions oubliées ───────────────────────────────────────────────────

  test "les suggestions se lisent, s'acceptent et s'écartent par jeton" do
    terminer!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney", quote: "on rappelle lundi")
    autre = @entry.meeting_action_suggestions.create!(body: "Prévenir les stagiaires")

    get "#{base}/meeting_action_suggestions", headers: @auth_lecteur
    liste = JSON.parse(response.body)["meeting_action_suggestions"]
    assert_equal 2, liste.size
    assert_equal "on rappelle lundi", liste.first["quote"]

    assert_difference -> { @entry.meeting_actions.count }, 1 do
      post "#{base}/meeting_action_suggestions/#{suggestion.id}/accept", headers: @auth_lecteur
    end
    corps = JSON.parse(response.body)
    assert_equal "accepted", corps.dig("meeting_action_suggestion", "status")
    assert_equal @entry.meeting_actions.last.id, corps["meeting_action_id"]
    assert_equal User.nova, @entry.meeting_actions.last.created_by

    post "#{base}/meeting_action_suggestions/#{suggestion.id}/accept", headers: @auth_lecteur
    assert_response :conflict
    assert_equal "already_resolved", JSON.parse(response.body).dig("error", "code")

    delete "#{base}/meeting_action_suggestions/#{autre.id}", headers: @auth_lecteur
    assert_response :no_content
    assert autre.reload.dismissed?
  end

  test "un événement d'un autre hub reste hors de portée du jeton" do
    autre_hub = hubs(:catalunya)
    autre_projet = Project.create!(hub: autre_hub, name: "Ailleurs", kind: "circle", creator: @orga)
    autre_schedule = autre_projet.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    autre_rec = Recording.compose!(bucket: autre_projet, creator: @orga, parent: autre_schedule,
                                   recordable: ScheduleEntry.new(starts_at: 1.day.ago), title: "Voisine")

    post "/api/v1/recordings/#{autre_rec.id}/minutes", headers: @auth_orga
    assert_response :not_found
  end
end

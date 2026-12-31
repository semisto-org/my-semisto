require "test_helper"

# T8 Réunions — le COMPTE RENDU par l'ÉCRAN : la carte badgée « Rédigé par Nova »
# (ISC-815), le geste réservé aux organisateurs et la modale de protection, la
# diffusion (ISC-832), et les actions oubliées acceptables d'un clic (ISC-831).
#
# La garde s'y prouve AUSSI par la porte, pas seulement au modèle : un POST forgé
# par un simple membre est un 403.
class MeetingMinutesWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)      # admin du hub, organisateur
    @lecteur = users(:two)   # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])
    @entry.designate_participants!([ @organizer.id, @lecteur.id ])
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def finish!
    @entry.start_meeting!(@organizer)
    @entry.end_meeting!(@organizer)
  end

  def write_by_nova!(text = "<h2>L'essentiel</h2><p>Trois chiffres.</p>", gabarit: nil)
    @entry.write_nova_minutes!(text, template_title: gabarit)
    @entry.reload
  end

  # ── La section, et son affordance ──────────────────────────────────────────

  test "un participant qui n'organise pas demande le compte rendu à Nova" do
    finish!
    sign_in @lecteur

    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @lecteur.id ]) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
  end

  # ── Le geste (ISC-815) ─────────────────────────────────────────────────────

  test "un organisateur demande la rédaction : le job part, une seule fois" do
    finish!
    sign_in @organizer

    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @organizer.id ]) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
  end

  test "un simple membre ne déclenche rien, même en forgeant le POST" do
    finish!
    @entry.designate_participants!([ @organizer.id ])
    sign_in @lecteur

    assert_no_enqueued_jobs(only: MeetingMinutesJob) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_response :forbidden
  end

  test "rien ne se rédige tant que la réunion n'est pas terminée" do
    sign_in @organizer
    assert_no_enqueued_jobs(only: MeetingMinutesJob) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_response :conflict
  end

  test "un compte rendu humain bloque la rédaction — sauf acquittement explicite" do
    finish!
    @entry.update!(minutes: "<p>Compte rendu tapé par Michael.</p>")
    sign_in @organizer

    assert_no_enqueued_jobs(only: MeetingMinutesJob) { post schedule_entry_minutes_path(@recording) }
    assert_response :conflict

    assert_enqueued_with(job: MeetingMinutesJob) { post schedule_entry_minutes_path(@recording, force: 1) }
  end

  # ── La diffusion (ISC-832) ─────────────────────────────────────────────────

  test "« Partager le compte rendu » re-prévient les participants — organisateurs seuls" do
    finish!
    write_by_nova!

    sign_in @lecteur
    post share_schedule_entry_minutes_path(@recording)
    assert_response :forbidden

    sign_in @organizer
    assert_difference -> { Notification.where(kind: "meeting_minutes").count }, 1 do
      post share_schedule_entry_minutes_path(@recording)
    end
    assert_equal @lecteur, Notification.where(kind: "meeting_minutes").last.recipient
  end

  # ── Les actions oubliées (ISC-831) ─────────────────────────────────────────

  test "accepter une suggestion crée la ligne du relevé et rejoue les deux listes" do
    finish!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney")
    sign_in @lecteur

    assert_difference -> { @entry.meeting_actions.count }, 1 do
      post accept_schedule_entry_meeting_action_suggestion_path(@recording, suggestion)
    end
    assert_response :no_content

    action = @entry.meeting_actions.last
    assert_equal "Relancer Ciney", action.body
    assert_equal User.nova, action.created_by
    assert_equal @lecteur, suggestion.reload.resolved_by
    # Deux fois acceptée = une seule ligne : le second POST est un 409.
    post accept_schedule_entry_meeting_action_suggestion_path(@recording, suggestion)
    assert_response :conflict
    assert_equal 1, @entry.meeting_actions.count
  end

  test "écarter une suggestion ne crée rien" do
    finish!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney")
    sign_in @lecteur

    assert_no_difference -> { @entry.meeting_actions.count } do
      delete schedule_entry_meeting_action_suggestion_path(@recording, suggestion)
    end
    assert_response :no_content
    assert suggestion.reload.dismissed?
  end

  test "les suggestions vivent en direct : accepter rejoue la liste chez les autres" do
    finish!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney")
    sign_in @lecteur
    stream = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :minutes ])

    assert_broadcasts(stream, 1) do
      post accept_schedule_entry_meeting_action_suggestion_path(@recording, suggestion)
    end
  end

  # ── « REGÉNÉRER LE RÉSUMÉ » (ISC-1091, #1173) ──────────────────────────────
  #
  # Le geste de rattrapage : un compte rendu écrit à la main n'a jamais eu de
  # résumé narratif, et re-rédiger tout le compte rendu pour en obtenir un serait
  # absurde. L'affordance suit la garde du contrôleur, qui suit celle des autres
  # gestes de réunion (`actionable_by?`).

  test "ISC-1091 — « Regénérer le résumé » enfile le job, et ne touche pas au compte rendu" do
    finish!
    write_by_nova!
    sign_in @organizer

    assert_enqueued_with(job: MeetingRecapSummaryJob, args: [ @entry.id, @organizer.id ]) do
      post schedule_entry_recap_summary_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
    assert_includes @entry.reload.minutes.body.to_plain_text, "Trois chiffres.",
                    "regénérer le résumé ne touche JAMAIS au compte rendu"
  end

  test "ISC-1091 — un POST forgé par un simple membre n'enfile rien" do
    finish!
    write_by_nova!
    sign_in @lecteur

    assert_no_enqueued_jobs(only: MeetingRecapSummaryJob) do
      post schedule_entry_recap_summary_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal "Seuls les organisateurs peuvent regénérer le résumé.", flash[:alert]
  end

  test "ISC-1091 — sans compte rendu, le geste le dit plutôt que d'appeler Nova pour rien" do
    finish!
    sign_in @organizer

    assert_no_enqueued_jobs(only: MeetingRecapSummaryJob) do
      post schedule_entry_recap_summary_path(@recording)
    end
    assert_equal "Il n'y a pas de compte rendu à résumer.", flash[:alert]
  end
end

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
    @orga = users(:one)      # admin du hub, organisateur
    @lecteur = users(:two)   # membre simple — borne les tests d'accès
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.days.ago.change(hour: 9), ends_at: 2.days.ago.change(hour: 17)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])
  end

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def terminer!
    @entry.start_meeting!(@orga)
    @entry.end_meeting!(@orga)
  end

  def ecrire_par_nova!(texte = "<h2>L'essentiel</h2><p>Trois chiffres.</p>", gabarit: nil)
    @entry.write_nova_minutes!(texte, template_title: gabarit)
    @entry.reload
  end

  # ── La section, et son affordance ──────────────────────────────────────────

  test "la section Compte rendu n'apparaît qu'une fois la réunion terminée" do
    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-section]", count: 0

    terminer!
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-section]"
    assert_select "[data-testid=meeting-minutes-empty]", text: /Pas encore de compte rendu/
  end

  # Michael, 2026-11-10 : participant d'une réunion organisée par un autre, il
  # avait déposé le transcript et attribué les voix, sans bouton pour Nova.
  test "« Demander à Nova » se rend aux organisateurs et aux participants, pas aux autres" do
    terminer!

    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-write]", text: "Demander à Nova"

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-write]", text: "Demander à Nova"

    @entry.designate_participants!([ @orga.id ])
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-section]", 1, "il LIT le compte rendu"
    assert_select "[data-testid=meeting-minutes-write]", count: 0
  end

  test "un participant qui n'organise pas demande le compte rendu à Nova" do
    terminer!
    connecter @lecteur

    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @lecteur.id ]) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
  end

  test "le badge « Rédigé par Nova » porte l'horodatage et le gabarit appliqué" do
    terminer!
    ecrire_par_nova!(gabarit: "Compte rendu Semisto")

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-nova-badge]", text: "Rédigé par Nova"
    assert_select "[data-testid=meeting-minutes-stamp]", text: /gabarit « Compte rendu Semisto »/
    assert_select "[data-testid=meeting-minutes-body]", text: /Trois chiffres/
    # ISC-445 — le compte rendu n'est PAS rendu deux fois sur la page.
    assert_select "[data-testid=event-minutes-body]", count: 0
  end

  test "un compte rendu écrit à la main s'affiche sans badge, et le geste passe par la modale" do
    terminer!
    @entry.update!(minutes: "<p>Compte rendu tapé par Michael.</p>")

    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-minutes-nova-badge]", count: 0
    assert_select "[data-testid=meeting-minutes-body]", text: /tapé par Michael/
    assert_select "dialog[data-testid=meeting-minutes-overwrite-modal]" do
      assert_select "[data-testid=meeting-minutes-write-confirm]"
    end
  end

  # ── Le geste (ISC-815) ─────────────────────────────────────────────────────

  test "un organisateur demande la rédaction : le job part, une seule fois" do
    terminer!
    connecter @orga

    assert_enqueued_with(job: MeetingMinutesJob, args: [ @entry.id, @orga.id ]) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
  end

  test "un simple membre ne déclenche rien, même en forgeant le POST" do
    terminer!
    @entry.designate_participants!([ @orga.id ])
    connecter @lecteur

    assert_no_enqueued_jobs(only: MeetingMinutesJob) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_response :forbidden
  end

  test "rien ne se rédige tant que la réunion n'est pas terminée" do
    connecter @orga
    assert_no_enqueued_jobs(only: MeetingMinutesJob) do
      post schedule_entry_minutes_path(@recording)
    end
    assert_response :conflict
  end

  test "un compte rendu humain bloque la rédaction — sauf acquittement explicite" do
    terminer!
    @entry.update!(minutes: "<p>Compte rendu tapé par Michael.</p>")
    connecter @orga

    assert_no_enqueued_jobs(only: MeetingMinutesJob) { post schedule_entry_minutes_path(@recording) }
    assert_response :conflict

    assert_enqueued_with(job: MeetingMinutesJob) { post schedule_entry_minutes_path(@recording, force: 1) }
  end

  # ── La diffusion (ISC-832) ─────────────────────────────────────────────────

  test "« Partager le compte rendu » re-prévient les participants — organisateurs seuls" do
    terminer!
    ecrire_par_nova!

    connecter @lecteur
    post share_schedule_entry_minutes_path(@recording)
    assert_response :forbidden

    connecter @orga
    assert_difference -> { Notification.where(kind: "meeting_minutes").count }, 1 do
      post share_schedule_entry_minutes_path(@recording)
    end
    assert_equal @lecteur, Notification.where(kind: "meeting_minutes").last.recipient
  end

  # ── Les actions oubliées (ISC-831) ─────────────────────────────────────────

  test "les suggestions de Nova s'affichent avec leur preuve, et deux gestes" do
    terminer!
    ecrire_par_nova!
    @entry.meeting_action_suggestions.create!(body: "Relancer Ciney", quote: "on rappelle lundi")

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_select "[data-testid=meeting-suggestions]" do
      assert_select "[data-testid=meeting-suggestion-body]", text: "Relancer Ciney"
      assert_select "[data-testid=meeting-suggestion-quote]", text: /on rappelle lundi/
      assert_select "[data-testid=meeting-suggestion-accept]", text: "Ajouter au relevé"
      assert_select "[data-testid=meeting-suggestion-dismiss]", text: "Ignorer"
    end
  end

  test "accepter une suggestion crée la ligne du relevé et rejoue les deux listes" do
    terminer!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney")
    connecter @lecteur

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
    terminer!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney")
    connecter @lecteur

    assert_no_difference -> { @entry.meeting_actions.count } do
      delete schedule_entry_meeting_action_suggestion_path(@recording, suggestion)
    end
    assert_response :no_content
    assert suggestion.reload.dismissed?
  end

  test "les suggestions vivent en direct : accepter rejoue la liste chez les autres" do
    terminer!
    suggestion = @entry.meeting_action_suggestions.create!(body: "Relancer Ciney")
    connecter @lecteur
    flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :minutes ])

    assert_broadcasts(flux, 1) do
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
    terminer!
    ecrire_par_nova!
    connecter @orga

    assert_enqueued_with(job: MeetingRecapSummaryJob, args: [ @entry.id, @orga.id ]) do
      post schedule_entry_recap_summary_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
    assert_includes @entry.reload.minutes.body.to_plain_text, "Trois chiffres.",
                    "regénérer le résumé ne touche JAMAIS au compte rendu"
  end

  test "ISC-1091 — l'entrée de menu ne se rend qu'aux organisateurs, et seulement avec un compte rendu" do
    terminer!
    connecter @orga
    get schedule_entry_path(@recording)
    assert_select "[data-testid=recap-summary-regenerate]", { count: 0 }, "rien à résumer sans compte rendu"

    ecrire_par_nova!
    get schedule_entry_path(@recording)
    assert_select "[data-testid=recap-summary-regenerate]", text: "Regénérer le résumé"

    connecter @lecteur
    get schedule_entry_path(@recording)
    assert_select "[data-testid=recap-summary-regenerate]", count: 0
  end

  test "ISC-1091 — un POST forgé par un simple membre n'enfile rien" do
    terminer!
    ecrire_par_nova!
    connecter @lecteur

    assert_no_enqueued_jobs(only: MeetingRecapSummaryJob) do
      post schedule_entry_recap_summary_path(@recording)
    end
    assert_redirected_to schedule_entry_path(@recording)
    assert_equal "Seuls les organisateurs peuvent regénérer le résumé.", flash[:alert]
  end

  test "ISC-1091 — sans compte rendu, le geste le dit plutôt que d'appeler Nova pour rien" do
    terminer!
    connecter @orga

    assert_no_enqueued_jobs(only: MeetingRecapSummaryJob) do
      post schedule_entry_recap_summary_path(@recording)
    end
    assert_equal "Il n'y a pas de compte rendu à résumer.", flash[:alert]
  end
end

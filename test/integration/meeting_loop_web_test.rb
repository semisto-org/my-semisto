require "test_helper"

# T10 Réunions (#997) — LA BOUCLE, par l'ÉCRAN.
#
# Ce qui fait qu'une réunion en appelle une autre : le rappel J-5 enrichi
# (ISC-826), l'appel à sujets J-7 (ISC-827), le mode projection (ISC-830),
# « Planifier la prochaine » sans date (ISC-833), la page du type et son
# registre des décisions (ISC-834) — et le rattrapage d'une réunion tenue sans
# qu'on ait cliqué « Démarrer » (retour de vérification prod).
class MeetingLoopWebTest < ActionDispatch::IntegrationTest
  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @type = @hub.meeting_types.create!(name: "Semisto Day", description: "un par trimestre")
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer,
                               access: "all_access")
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    @june = edit!("Semisto Day — été", 90.days.ago.change(hour: 9), 90.days.ago.change(hour: 17))
    @recording = @june.recording
  end

  def edit!(title, start, finish = nil, type: @type)
    recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
                                   recordable: ScheduleEntry.new(starts_at: start, ends_at: finish, meeting_type: type),
                                   title: title)
    entry = recording.recordable
    entry.designate_organizers!([ @organizer.id ])
    entry.designate_participants!([ @organizer.id, @lecteur.id ])
    entry
  end

  def sign_in(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def finish!(entry)
    entry.start_meeting!(@organizer)
    entry.end_meeting!(@organizer)
    entry
  end

  # ── ISC-834 — la page du type ───────────────────────────────────────────────
  # Elle est en React (`/app/meetings/types/:id`) : la page v1 y redirige (`react_redirects_test`,
  # qui prouve aussi le 404 d'un type d'un autre hub). Ses règles sont prouvées par l'API
  # (`api_meeting_types_test`) : éditions et taux d'actions, registre des décisions, éditions d'un
  # projet fermé absentes pour qui n'y a pas accès, type d'un autre hub introuvable.

  # ── ISC-833 — planifier la prochaine ────────────────────────────────────────

  # Le composer de la prochaine édition est celui de l'app (`/app/events/new?next_from=`) : la page v1 y redirige. Ses
  # règles se prouvent ailleurs, sur ce que lit l'écran : le type, le titre par défaut (le NOM DU TYPE), les personnes et
  # « toute la journée » repartent, la date reste VIDE et une édition non terminée n'offre rien (`api_my_events_test`,
  # « new avec next_from ») ; la date vide ET obligatoire se prouve dans `Events.test.tsx` (« Planifier la prochaine »).
  test "« Planifier la prochaine » mène au composer React, prégarni par l'édition terminée" do
    finish!(@june)
    sign_in @organizer
    get new_schedule_entry_next_edition_path(@recording)
    assert_redirected_to "/app/events/new?hub=#{@hub.id}&next_from=#{@recording.id}&target_project_id=#{@project.id}"
  end

  test "planifier la prochaine sur une réunion non terminée est refusé" do
    sign_in @organizer
    get new_schedule_entry_next_edition_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_match(/typée et terminée/, flash[:alert])
  end

  test "la prochaine édition créée retrouve la précédente — la boucle est bouclée" do
    finish!(@june)
    sign_in @organizer
    post schedule_schedule_entries_path(@schedule), params: {
      schedule_entry: { title: "Semisto Day — automne", meeting_type_id: @type.id,
                        starts_at_date: 30.days.from_now.to_date.iso8601, starts_at_time: "09:30" }
    }
    following = ScheduleEntry.joins(:recording).order(:id).last
    assert_equal @type.id, following.meeting_type_id
    assert_equal @june.id, following.previous_meeting(@organizer).id
  end

  # ── ISC-830 — le mode projection ────────────────────────────────────────────

  # ── #1170 — CE TEST A CHANGÉ DE VERDICT, ET C'EST LE RENVERSEMENT ──────────
  #
  # Il disait 404 : un projet `invite_only` était invisible. Depuis la décision de
  # Michael du 2026-09-09 (« il n'y aurait pas de projet secret dans Terranova »),
  # `invite_only` ne gouverne plus que l'ÉCRITURE : le mur d'un projet du hub se
  # LIT par tout membre du hub. Ce qui reste fermé — et ce que ce test garde
  # désormais — c'est d'y ÉCRIRE : aucune affordance rendue, et le modèle refuse.
  test "le mur d'un projet fermé se LIT, mais ne s'écrit pas (#1170)" do
    closed = Project.create!(hub: @hub, name: "Bureau", kind: "circle", creator: @organizer, access: "invite_only")
    calendar = closed.install_tool!(kind: "schedule", name: "Agenda", creator: @organizer).root_recording
    hidden = Recording.compose!(bucket: closed, creator: @organizer, parent: calendar,
                                recordable: ScheduleEntry.new(starts_at: 1.hour.ago), title: "Bureau")

    sign_in @lecteur

    # La frontière, elle, est au modèle (ISC-1072).
    assert_not closed.writable_by?(@lecteur)
  end

  # ── ISC-826 — le rappel J-5 enrichi ─────────────────────────────────────────

  test "la ligne du rappel porte les deux comptes et le lien vers l'ordre du jour" do
    september = edit!("Semisto Day — automne", 5.days.from_now.change(hour: 9))
    september.agenda_items.create!(kind: "point", title: "Météo", position: 1)
    @june.meeting_actions.create!(body: "Signer le devis", created_by: @organizer)
    @june.meeting_actions.create!(body: "Écrire le protocole", created_by: @organizer)
    Notification.create!(recipient: @organizer, actor: @organizer, recording: september.recording, kind: "reminder")

    sign_in @organizer
    get panneau_notifications_path
    assert_select "[data-testid=notif-meeting-brief]", text: /2 tâches encore ouvertes de la dernière fois/
    assert_select "[data-testid=notif-meeting-brief]", text: /1 point à l'ordre du jour/
    assert_select "[data-testid=notif-meeting-agenda]" do |link|
      assert_equal "#{schedule_entry_path(september.recording)}#ordre-du-jour", link.first["href"]
    end
  end

  test "un rappel d'événement ordinaire reste nu — rien à préparer" do
    ordinary = edit!("Chantier participatif", 5.days.from_now.change(hour: 9), nil, type: nil)
    Notification.create!(recipient: @organizer, actor: @organizer, recording: ordinary.recording, kind: "reminder")

    sign_in @organizer
    get panneau_notifications_path
    assert_select "[data-testid=notif-meeting-brief]", count: 0
  end

  # ── ISC-827 — l'appel à sujets ──────────────────────────────────────────────

  test "la ligne de l'appel à sujets dit ce qu'on attend" do
    Notification.create!(recipient: @lecteur, actor: @organizer, recording: @recording, kind: "meeting_topics")

    sign_in @lecteur
    get panneau_notifications_path
    assert_select "[data-testid=notif-topics-invite]", text: /Propose tes points sur la fiche de la réunion/
  end

  # ── « Cette réunion a eu lieu » (retour de vérification prod) ────────────────

  test "le rattrapage ouvre l'après : la réunion devient terminée, sans présents inventés" do
    sign_in @organizer
    post meeting_held_schedule_entry_path(@recording), params: {
      schedule_entry: { meeting_started_at_date: 90.days.ago.to_date.iso8601, meeting_started_at_time: "09:00",
                        meeting_ended_at_date: 90.days.ago.to_date.iso8601, meeting_ended_at_time: "17:00" }
    }
    assert_redirected_to schedule_entry_path(@recording)
    @june.reload
    assert @june.meeting_ended?
    assert_empty @june.attended_users.to_a
  end

  test "un POST forgé par un non-organisateur est refusé" do
    sign_in @lecteur
    post meeting_held_schedule_entry_path(@recording)
    assert_redirected_to schedule_entry_path(@recording)
    assert_match(/organisateur/, flash[:alert])
    assert @june.reload.meeting_upcoming?
  end
end

require "test_helper"

# ISC-1060→1063 (#1168) — « déjà traité », par l'ÉCRAN. Retour d'usage de Michael
# après la réunion Academy du 2026-09-09 : des points de l'ordre du jour avaient
# été réglés en discutant AVANT la réunion, et rien ne permettait de les solder
# sans y passer. Ce banc prouve les deux moitiés de la réponse : le geste (une
# case à cocher sur la ligne, réservée aux organisateurs) et son ABSENCE d'effet
# sur le curseur — c'est la seconde qui fait toute la demande.
class AgendaCoverWebTest < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @organizer = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @organizer)
    [ @organizer, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @organizer).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @organizer, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.hours.ago, ends_at: 2.hours.from_now),
      title: "Point Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @organizer.id ])

    Current.user = @organizer
    @weather = @entry.agenda_items.create!(kind: "point", title: "Météo", position: 0, duration_minutes: 15)
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", position: 1)
    @pause = @entry.agenda_items.create!(kind: "pause", position: 2, duration_minutes: 20)
    @misc = @entry.agenda_items.create!(kind: "point", title: "Divers", position: 3)
    Current.user = nil
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])

  def connected(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── Le geste ────────────────────────────────────────────────────────────────

  test "l'organisateur marque un point traité, puis le rouvre — 204 et une diffusion chacun" do
    connected @organizer

    assert_broadcasts flux, 1 do
      post cover_schedule_entry_agenda_item_path(@recording, @budget)
    end
    assert_response :no_content
    assert @budget.reload.covered?
    assert_equal @organizer, @budget.covered_by

    assert_broadcasts flux, 1 do
      delete cover_schedule_entry_agenda_item_path(@recording, @budget)
    end
    assert_response :no_content
    assert_not @budget.reload.covered?
  end

  test "LE CŒUR — marquer traité un point qu'on n'a pas abordé ne déplace pas la réunion" do
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@weather, @organizer)
    from = @entry.reload.current_agenda_item_since
    connected @organizer

    post cover_schedule_entry_agenda_item_path(@recording, @misc)

    assert_response :no_content
    assert @misc.reload.covered?
    assert_equal @weather.id, @entry.reload.current_agenda_item_id
    assert_equal from, @entry.current_agenda_item_since
  end

  test "marquer traité le point COURANT avance au premier point NON TRAITÉ" do
    @entry.start_meeting!(@organizer)
    @entry.move_to_agenda_item!(@weather, @organizer)
    @budget.cover!(@organizer) # réglé au café : le curseur doit l'enjamber
    connected @organizer

    post cover_schedule_entry_agenda_item_path(@recording, @weather)

    assert_response :no_content
    assert @weather.reload.covered?
    assert_equal @pause.id, @entry.reload.current_agenda_item_id,
                 "la pause suit le budget déjà traité — une pause n'est jamais « traitée », elle se vit"
  end

  # ── Les refus (la garde est au modèle, l'écran la traduit) ──────────────────

  test "un participant qui forge le POST reçoit 403 — masquer un bouton n'est pas une frontière" do
    @budget.cover!(@organizer)
    @weather.uncover!(@organizer)
    connected @lecteur

    post cover_schedule_entry_agenda_item_path(@recording, @weather)
    assert_response :forbidden
    assert_not @weather.reload.covered?

    delete cover_schedule_entry_agenda_item_path(@recording, @budget)
    assert_response :forbidden
    assert @budget.reload.covered?
  end

  test "une PAUSE ne se marque pas traitée — 422" do
    connected @organizer

    post cover_schedule_entry_agenda_item_path(@recording, @pause)
    assert_response :unprocessable_content
    assert_not @pause.reload.covered?
  end

  test "isolation inter-hubs : le point d'un autre hub n'existe pas" do
    foreign = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @organizer)
    schedule = foreign.install_tool!(kind: "schedule", name: "Calendari", creator: @organizer).root_recording
    elsewhere = Recording.compose!(bucket: foreign, creator: @organizer, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Reunió")
    connected @organizer

    post cover_schedule_entry_agenda_item_path(elsewhere, @budget)
    assert_response :not_found
    assert_not @budget.reload.covered?
  end

  # ── Le rendu ────────────────────────────────────────────────────────────────
end

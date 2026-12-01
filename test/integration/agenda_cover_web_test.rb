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
    @orga = users(:one)
    @lecteur = users(:two)
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 2.hours.ago, ends_at: 2.hours.from_now),
      title: "Point Academy")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])

    Current.user = @orga
    @meteo = @entry.agenda_items.create!(kind: "point", title: "Météo", position: 0, duration_minutes: 15)
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", position: 1)
    @pause = @entry.agenda_items.create!(kind: "pause", position: 2, duration_minutes: 20)
    @divers = @entry.agenda_items.create!(kind: "point", title: "Divers", position: 3)
    Current.user = nil
  end

  def flux = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :agenda ])

  def connecte(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  # ── Le geste ────────────────────────────────────────────────────────────────

  test "l'organisateur marque un point traité, puis le rouvre — 204 et une diffusion chacun" do
    connecte @orga

    assert_broadcasts flux, 1 do
      post cover_schedule_entry_agenda_item_path(@recording, @budget)
    end
    assert_response :no_content
    assert @budget.reload.covered?
    assert_equal @orga, @budget.covered_by

    assert_broadcasts flux, 1 do
      delete cover_schedule_entry_agenda_item_path(@recording, @budget)
    end
    assert_response :no_content
    assert_not @budget.reload.covered?
  end

  test "LE CŒUR — marquer traité un point qu'on n'a pas abordé ne déplace pas la réunion" do
    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(@meteo, @orga)
    depuis = @entry.reload.current_agenda_item_since
    connecte @orga

    post cover_schedule_entry_agenda_item_path(@recording, @divers)

    assert_response :no_content
    assert @divers.reload.covered?
    assert_equal @meteo.id, @entry.reload.current_agenda_item_id
    assert_equal depuis, @entry.current_agenda_item_since
  end

  test "marquer traité le point COURANT avance au premier point NON TRAITÉ" do
    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(@meteo, @orga)
    @budget.cover!(@orga) # réglé au café : le curseur doit l'enjamber
    connecte @orga

    post cover_schedule_entry_agenda_item_path(@recording, @meteo)

    assert_response :no_content
    assert @meteo.reload.covered?
    assert_equal @pause.id, @entry.reload.current_agenda_item_id,
                 "la pause suit le budget déjà traité — une pause n'est jamais « traitée », elle se vit"
  end

  # ── Les refus (la garde est au modèle, l'écran la traduit) ──────────────────

  test "un participant qui forge le POST reçoit 403 — masquer un bouton n'est pas une frontière" do
    @budget.cover!(@orga)
    @meteo.uncover!(@orga)
    connecte @lecteur

    post cover_schedule_entry_agenda_item_path(@recording, @meteo)
    assert_response :forbidden
    assert_not @meteo.reload.covered?

    delete cover_schedule_entry_agenda_item_path(@recording, @budget)
    assert_response :forbidden
    assert @budget.reload.covered?
  end

  test "une PAUSE ne se marque pas traitée — 422" do
    connecte @orga

    post cover_schedule_entry_agenda_item_path(@recording, @pause)
    assert_response :unprocessable_content
    assert_not @pause.reload.covered?
  end

  test "isolation inter-hubs : le point d'un autre hub n'existe pas" do
    etrangere = Project.create!(hub: hubs(:catalunya), name: "Ailleurs", kind: "circle", creator: @orga)
    schedule = etrangere.install_tool!(kind: "schedule", name: "Calendari", creator: @orga).root_recording
    ailleurs = Recording.compose!(bucket: etrangere, creator: @orga, parent: schedule,
      recordable: ScheduleEntry.new(starts_at: 1.day.from_now), title: "Reunió")
    connecte @orga

    post cover_schedule_entry_agenda_item_path(ailleurs, @budget)
    assert_response :not_found
    assert_not @budget.reload.covered?
  end

  # ── Le rendu ────────────────────────────────────────────────────────────────

  test "un point traité se lit d'un coup d'œil : case cochée, titre barré, compteur n/N" do
    @budget.cover!(@orga)
    connecte @orga
    get schedule_entry_path(@recording)
    assert_response :success

    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-cover][data-covered=true]" do
      assert_select "[aria-label=?]", "Marquer ce point comme à traiter"
    end
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-title].line-through"
    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-cover][data-covered=false]" do
      assert_select "[aria-label=?]", "Marquer ce point comme traité"
    end
    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-title].line-through", count: 0

    # Le compteur se recalcule à chaque rendu, jamais stocké — et la pause n'y
    # compte pas : elle ne se traite pas.
    assert_select "[data-testid=agenda-covered-count]", text: "1/3 points traités"
  end

  test "la PAUSE n'a pas de case à cocher" do
    connecte @orga
    get schedule_entry_path(@recording)

    assert_select "#row_agenda_item_#{@pause.id} [data-testid=agenda-item-cover]", count: 0
  end

  test "le point COURANT garde son habit et ne porte pas la case" do
    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(@meteo, @orga)
    connecte @orga
    get schedule_entry_path(@recording)

    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-status-current]"
    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-item-cover]", count: 0
    assert_select "#row_agenda_item_#{@meteo.id} [data-testid=agenda-current-finish]"
  end

  test "chez un participant, la section n'est pas éditable — la case ne se révèle pas" do
    @budget.cover!(@orga)
    connecte @lecteur
    get schedule_entry_path(@recording)
    assert_response :success

    # Le HTML de l'ODJ est rendu UNE FOIS pour tous (il part aussi en diffusion) :
    # ce n'est donc pas son absence qui protège, c'est le wrapper par utilisateur
    # — `.agenda-outil` sous `data-agenda-editable="false"` ne s'affiche pas, et
    # la vraie garde reste au modèle (le 403 ci-dessus). L'état, lui, reste
    # LISIBLE : le pendant `.agenda-lecture` porte la coche.
    assert_select "[data-testid=agenda-section][data-agenda-editable=false]"
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-status-done]"
    assert_select "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-title].line-through"
  end
end

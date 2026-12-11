require "application_system_test_case"

# Calendrier GÉNÉRAL (art. 1120, G1) — mêmes interactions modales que le Schedule
# projet, portées au calendrier cross-projet : clic sur un événement → modale de
# détails ; clic sur une case vide → composer RICHE prérempli à la date, AVEC
# sélecteur de projet/hub cible ; création aboutie depuis la modale sur le
# calendrier général. Miroir de test/system/schedule_modals_test.rb.
#
# ⚠️ MÊME FLAKINESS RÉSIDUELLE CONNUE (~35-40 %) que schedule_modals_test : Selenium
# + headless Chrome lâchent par intermittence un input synthétique (clic/frappe/
# Échap) — cause racine hors périmètre test (migrer vers Ferrum/Cuprite ou Chrome
# headful). Voir le diagnostic détaillé dans schedule_modals_test.rb.
#
# `view: "calendar"` sur les visites du calendrier : #580 a renversé le défaut de
# l'outil — il s'ouvre sur l'AGENDA, comme le vrai Basecamp (VISUAL-SPEC.md §12), et
# la grille se demande. Ces tests mesurent la grille ; ils la nomment désormais.
class CalendarGeneralModalsTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub # = current_hub par défaut
    @project = Project.create!(hub: @hub, name: "Cursus 2026-2027", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @user).root_recording
  end

  def wait_for_dialog_focus(timeout: ATTENTE_SERVEUR)
    deadline = Time.now + timeout
    until page.evaluate_script("!!(document.activeElement && document.activeElement.closest('dialog[open]'))")
      raise "le focus n'est jamais entré dans le <dialog> ouvert" if Time.now > deadline
      sleep 0.1
    end
  end

  def add_event(title:, starts_at:, ends_at: nil, location: nil, all_day: false)
    Recording.compose!(bucket: @project, creator: @user, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: starts_at, ends_at: ends_at, location: location, all_day: all_day),
      title: title)
  end

  # ISC-448 — la fiche d'événement est une PAGE PLEINE depuis le 2026-07-31
  # (décision Michael, d'après son Basecamp). Le clic navigue, il n'ouvre plus de
  # dialog — ici comme dans le calendrier de projet.
  #
  # #1379 (ISC-1465) — sur le calendrier du HUB, le clic ouvre d'abord la BULLE
  # (« ouvrir un événement fait perdre la grille », Michael, 2026-09-22), et son
  # unique bouton « Ouvrir » mène à cette même page pleine.
  test "clic sur un événement du calendrier général ouvre sa page" do
    rec = add_event(title: "Atelier taille douce",
                    starts_at: Date.current.beginning_of_month.change(day: 14, hour: 10),
                    ends_at: Date.current.beginning_of_month.change(day: 14, hour: 12),
                    location: "Serre")
    sign_in_as @user
    visit calendar_path(month: Date.current.strftime("%Y-%m"), view: "calendar", ancienne: 1)

    within("[data-testid=calendar-grid]") { click_link "Atelier taille douce", match: :first }
    assert_selector "[data-testid=cal-bubble]:not([hidden]) [data-testid=bubble-title]",
                    text: "Atelier taille douce", wait: ATTENTE_SERVEUR
    find("[data-testid=cal-bubble] [data-testid=bubble-open]").click

    assert_current_path schedule_entry_path(rec)
    assert_no_selector "[data-testid=event-detail-modal]"
    assert_selector "[data-testid=event-title]", text: "Atelier taille douce"
    assert_selector "[data-testid=event-location]", text: "Serre"
    assert_selector "[data-testid=event-date-chip]"
    screenshot_responsive("calendar-general-event-page")
  end

  test "clic sur une case vide ouvre le composer riche prérempli à la date avec sélecteur de projet" do
    sign_in_as @user
    visit calendar_path(month: Date.current.strftime("%Y-%m"), view: "calendar", ancienne: 1)

    day = Date.current.beginning_of_month + 14
    wait_for_stimulus("schedule-grid")
    find("[data-testid=day-cell-#{day.iso8601}]").click

    assert_selector "[data-testid=schedule-composer-modal][open]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=schedule-entry-form]"
    assert_selector "[data-testid=target-project-select]" # cross-projet : choix de la cible
    assert_field "schedule_entry[starts_at_date]", with: day.iso8601
    screenshot_responsive("calendar-general-composer-modal")
  end

  test "création d'un événement depuis la modale du calendrier général, dans le projet choisi" do
    sign_in_as @user
    visit calendar_path(month: Date.current.strftime("%Y-%m"), view: "calendar", ancienne: 1)

    day = Date.current.beginning_of_month + 12
    wait_for_stimulus("schedule-grid")
    find("[data-testid=day-cell-#{day.iso8601}]").click

    assert_selector "[data-testid=schedule-composer-modal][open]", wait: ATTENTE_SERVEUR
    assert_field "schedule_entry[starts_at_date]", with: day.iso8601
    wait_for_dialog_focus

    within("[data-testid=schedule-composer-modal]") do
      # 2026-10-28 — le calendrier cible est une liste avec recherche.
      find("[data-testid=target-project-button]").click
      find("[data-testid=target-project-search]").fill_in with: @project.name.first(5)
      find("[data-testid=target-project-list] [data-value='#{@project.id}']").click
      fill_in "schedule_entry[title]", with: "Réunion de chantier"
      assert_field "schedule_entry[title]", with: "Réunion de chantier"
      click_button I18n.t("ui.ajouter_l_evenement")
    end

    assert_text "Réunion de chantier", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=schedule-composer-modal]"
    assert_equal 1, @schedule.children.where(recordable_type: "ScheduleEntry").count
  end
end

require "application_system_test_case"

# ISC-1060→1063 (#1168) — « déjà traité », AU NAVIGATEUR. Le geste que Michael
# demandait après la réunion Academy du 2026-09-09 : pendant une réunion en
# cours, cocher un point qui N'EST PAS le point courant — il se barre, le
# compteur avance, et le curseur ne bouge pas d'un cran. Puis on décoche.
#
# Sert aussi de banc de captures pour la PR (desktop 1440 · mobile 390).
class AgendaCoverTest < ApplicationSystemTestCase
  setup do
    @orga = users(:one)
    @lecteur = users(:two)
    # Le hub COURANT d'une session est la première appartenance : on ancre tout
    # le monde sur wallonie (même parade qu'agenda_odj_test).
    @hub = hubs(:wallonie)
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    type = @hub.meeting_types.create!(name: "Point Academy")
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 1.hour.ago, ends_at: 2.hours.from_now, meeting_type: type),
      title: "Point Academy — septembre")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @lecteur.id ])

    Current.user = @orga
    @meteo = @entry.agenda_items.create!(kind: "point", title: "Météo et tour d'ouverture", duration_minutes: 15, position: 0)
    @budget = @entry.agenda_items.create!(kind: "point", title: "Budget pépinière", duration_minutes: 30, position: 1)
    @cursus = @entry.agenda_items.create!(kind: "point", title: "Bilan du cursus", duration_minutes: 20, position: 2)
    Current.user = nil

    # La réunion tourne déjà, curseur sur le premier point : c'est la situation
    # réelle du 09/09 — on est « dans » le point 1 et deux points plus bas ont
    # été réglés en discutant avant.
    @entry.start_meeting!(@orga)
    @entry.move_to_agenda_item!(@meteo, @orga)
  end

  test "cocher un point NON courant le barre sans déplacer la réunion, puis se décoche" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=agenda-point][data-agenda-current='true']", text: "Météo"
    # Retouche Michael (2026-09-21) : à zéro, la jauge se tait.
    assert_no_selector "[data-testid=agenda-covered-count]"

    # LE GESTE — la case ronde du point « Budget pépinière », qui n'est pas le
    # point courant. La réponse est un 204 : tout ce qui change à l'écran arrive
    # par la diffusion Turbo.
    js_click "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-cover]"

    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-cover][data-covered='true']", wait: 10
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-title].line-through"
    assert_selector "[data-testid=agenda-covered-count]", text: "1/3 points traités"

    # LE CŒUR — la réunion n'a pas bougé.
    assert_selector "[data-testid=agenda-point][data-agenda-current='true']", text: "Météo"
    assert_equal @meteo.id, @entry.reload.current_agenda_item_id

    capturer("reunions-r2-point-traite")

    # LE CURSEUR SAUTE LE POINT TRAITÉ — « Terminer ce point » depuis Météo
    # atterrit sur « Bilan du cursus », pas sur le budget déjà soldé.
    js_click "[data-testid=agenda-current-finish]"
    assert_selector "[data-testid=agenda-point][data-agenda-current='true']", text: "Bilan du cursus", wait: 10
    assert_equal @cursus.id, @entry.reload.current_agenda_item_id
    assert_selector "[data-testid=agenda-covered-count]", text: "2/3 points traités"

    capturer("reunions-r2-curseur-saute")

    # RÉVERSIBLE — on décoche le budget, il redevient à traiter.
    js_click "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-cover]"
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-cover][data-covered='false']", wait: 10
    assert_selector "[data-testid=agenda-covered-count]", text: "1/3 points traités"
    assert_not @budget.reload.covered?
  end

  test "un participant ne voit AUCUNE case à cocher — l'affordance ne se révèle pas" do
    @budget.cover!(@orga)
    sign_in_as @lecteur
    visit schedule_entry_path(@recording)
    assert_selector "[data-testid=agenda-section]", wait: ATTENTE_SERVEUR

    # Le HTML de l'ODJ est rendu une fois pour tous (il part aussi en diffusion) :
    # c'est le wrapper par utilisateur qui décide, et `visible: true` le prouve
    # au navigateur — la vraie garde reste au modèle (403 côté contrôleur).
    assert_no_selector "[data-testid=agenda-item-cover]"
    # L'ÉTAT, lui, se lit : le point traité est barré et porte sa coche.
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-status-done]"
    assert_selector "#row_agenda_item_#{@budget.id} [data-testid=agenda-item-title].line-through"
    capturer("reunions-r2-vue-participant")
  end

  # Captures desktop 1440 et mobile 390 (la largeur demandée pour la PR ; le
  # helper maison visait 414 ; depuis #1215 il vise 390 par émulation, cette
  # parade locale fait donc doublon).
  def capturer(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)
    [ [ :desktop, [ 1440, 1000 ] ], [ :mobile, [ 390, 844 ] ] ].each do |label, taille|
      page.driver.browser.manage.window.resize_to(*taille)
      hauteur = page.evaluate_script(
        "Math.max(document.body.scrollHeight, document.documentElement.scrollHeight)"
      ).to_i
      page.driver.browser.manage.window.resize_to(taille[0], [ hauteur + 100, taille[1] ].max)
      page.execute_script("window.scrollTo(0, 0)")
      page.save_screenshot(dir.join("#{nom}-#{label}.png").to_s)
    end
    page.driver.browser.manage.window.resize_to(1440, 1000)
  end
end

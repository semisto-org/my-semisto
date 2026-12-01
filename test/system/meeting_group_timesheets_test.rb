require "application_system_test_case"

# #1140 — POINTER LES HEURES DE TOUS LES PARTICIPANTS, au navigateur.
#
# Le parcours entier, celui que Michael décrit : l'organisateur ouvre la modale
# depuis la page de la réunion, décoche quelqu'un, met des kilomètres à un
# autre, le passe en Semos, envoie — et lit la confirmation sans avoir quitté la
# page. Puis on se connecte COMME la personne pointée et on va voir sa ligne
# dans « Mes heures » : c'est la preuve que la ligne lui appartient vraiment.
#
# Le second banc mesure la modale à 390 px : aucun débordement horizontal.
# Sert aussi de banc de captures pour la PR.
class MeetingGroupTimesheetsTest < ApplicationSystemTestCase
  MOBILE_390 = [ 390, 844 ].freeze

  setup do
    @orga = users(:one)
    @hub = hubs(:wallonie)
    # Le hub courant d'une session est la première appartenance — on ancre
    # l'organisateur sur wallonie (même parade que meeting_actions_test).
    @orga.memberships.find_by(hub: @hub).update!(created_at: 10.years.ago)
    @invite = users(:two)
    @tiers = User.create!(email_address: "trois-sys@example.com", full_name: "Trois Aulne", password: "password")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga,
                               access: "all_access", time_tracking_enabled: true)
    [ @orga, @invite, @tiers ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    debut = 3.days.ago.change(hour: 9, min: 30)
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
                                    recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 150.minutes),
                                    title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.update!(meeting_started_at: debut, meeting_ended_at: debut + 150.minutes)
    @entry.designate_organizers!([ @orga.id ])
    @entry.designate_participants!([ @orga.id, @invite.id, @tiers.id ])
  end

  test "l'organisateur pointe la réunion pour tout le monde, et chacun retrouve SA ligne" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)

    js_click "[data-testid=group-timesheets-open]"
    assert_selector "[data-testid=group-timesheets-modal]", wait: ATTENTE_SERVEUR
    # La durée arrive préremplie depuis la réunion (150 min → 2,5), la note aussi.
    assert_equal "2.5", find("[data-testid=group-timesheets-hours]").value
    assert_equal "Semisto Day — automne", find("[data-testid=group-timesheets-note]").value

    capture("1140-modale")

    # On décoche le tiers, on met 18 km à l'invité et on le passe en Semos.
    js_click "[data-testid=group-timesheets-check-#{@tiers.id}]"
    js_fill "people[#{@invite.id}][kilometers]", "18"
    choisir!("[data-testid=group-timesheets-volunteer-#{@invite.id}]")

    js_submit "[data-testid=group-timesheets-submit]"

    assert_selector "[data-testid=group-timesheets-confirmation]", text: "2 lignes pointées", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=group-timesheets-modal]"
    capture("1140-confirmation")

    ligne = Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id }).find_by(user_id: @invite.id)
    assert_equal 18, ligne.kilometers
    assert_not ligne.billable?
    assert_nil Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id }).find_by(user_id: @tiers.id)

    # Et la ligne APPARTIENT à l'invité : c'est dans SES heures qu'il la trouve.
    sign_in_as @invite
    visit my_timesheets_path
    assert_text "Semisto Day — automne"
  end

  # #1358 — LE VIEWPORT PASSE PAR LE HELPER DU SOCLE, et pour une raison mesurée
  # (#1347) : ce test posait `Emulation.setDeviceMetricsOverride` à la main puis
  # mesurait `scrollWidth - clientWidth` ET `window.innerWidth` dans la foulée.
  # Blink pose le viewport de mise en page tout de suite et POSTE le
  # redimensionnement du widget : `innerWidth` — qui servait ici de viewport de
  # référence — pouvait donc rendre la largeur du test PRÉCÉDENT, et l'oracle
  # « la modale déborde-t-elle du viewport ? » comparait la boîte à un nombre
  # qui n'était pas la largeur de l'écran. `en_mobile` attend l'événement
  # `resize`, rend la largeur MESURÉE, et rend la fenêtre au bureau en `ensure`
  # — l'ancien `clearDeviceMetricsOverride` de fin de test, lui, sautait dès
  # qu'une assertion rougissait, et laissait le viewport émulé au test suivant.
  test "à 390 px, la modale tient à l'écran : aucun débordement horizontal" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)

    en_mobile(largeur: MOBILE_390[0], hauteur: MOBILE_390[1]) do |viewport|
      js_click "[data-testid=group-timesheets-open]"
      assert_selector "[data-testid=group-timesheets-modal]", wait: ATTENTE_SERVEUR

      debordement = page.evaluate_script(<<~JS)
        (() => {
          const boite = document.querySelector('[data-testid=group-timesheets-modal] .tn-modal-box');
          return { largeur: Math.round(boite.getBoundingClientRect().width),
                   scroll: boite.scrollWidth - boite.clientWidth };
        })()
      JS

      assert_operator debordement["largeur"], :<=, viewport,
        "la modale déborde du viewport de 390 px (#{debordement['largeur']} px)"
      assert_operator debordement["scroll"], :<=, 1,
        "le contenu de la modale déborde horizontalement de #{debordement['scroll']} px"
      # Chaque ligne reste lisible : nom, km, nature — les trois sont là, et le NOM
      # a une largeur réelle. C'est la mesure qui a fait changer la mise en page :
      # sur une seule rangée, le nom tombait à zéro px derrière les kilomètres et
      # le segment, et il ne restait que l'avatar (vu en capture).
      assert_selector "[data-testid=group-timesheets-person]", minimum: 3
      assert_selector "[data-testid=group-timesheets-km-#{@invite.id}]", visible: :all

      largeur_nom = page.evaluate_script(<<~JS)
        Math.round(document.querySelector('[data-testid=group-timesheets-person] [data-testid=group-timesheets-name]')
                           .getBoundingClientRect().width)
      JS
      assert_operator largeur_nom, :>, 80,
        "le nom ne fait que #{largeur_nom} px de large à 390 px — on coche quelqu'un sans pouvoir le lire"
    end
  end

  # ISC-1237 (#1242) — la case suit le segment DE SA PERSONNE, et pas celui du
  # voisin. Mesuré au rendu : une case `hidden` n'est pas `visible?`.
  test "la case « hors forfait » est par personne, et suit son propre segment" do
    sign_in_as @orga
    visit schedule_entry_path(@recording)

    js_click "[data-testid=group-timesheets-open]"
    assert_selector "[data-testid=group-timesheets-modal]", wait: ATTENTE_SERVEUR

    # Tout le monde part sur « Facturable » : les trois cases sont là, décochées.
    [ @orga, @invite, @tiers ].each do |personne|
      assert_selector "[data-testid=group-timesheets-beyond-row-#{personne.id}]", visible: true
      assert_not find("[data-testid=group-timesheets-beyond-#{personne.id}]", visible: :all).checked?
    end

    # On coche l'invité, et on passe le tiers en Semos.
    cocher!("[data-testid=group-timesheets-beyond-#{@invite.id}]")
    choisir!("[data-testid=group-timesheets-volunteer-#{@tiers.id}]")

    # La case du tiers a disparu ; celle de l'invité est intacte. C'est
    # l'isolement par instance de contrôleur qui se prouve ici.
    assert_no_selector "[data-testid=group-timesheets-beyond-row-#{@tiers.id}]"
    assert_selector "[data-testid=group-timesheets-beyond-row-#{@invite.id}]", visible: true
    assert find("[data-testid=group-timesheets-beyond-#{@invite.id}]", visible: :all).checked?
    capture("1242-pointage-groupe-hors-forfait")

    js_submit "[data-testid=group-timesheets-submit]"
    assert_selector "[data-testid=group-timesheets-confirmation]", wait: ATTENTE_SERVEUR

    lignes = Timesheet.joins(:recording).where(recordings: { bucket_id: @project.id }).index_by(&:user_id)
    assert lignes[@invite.id].beyond_package?
    assert lignes[@invite.id].billable?
    assert_not lignes[@tiers.id].billable?
    assert_not lignes[@tiers.id].beyond_package?
    assert_not lignes[@orga.id].beyond_package?
  end

  private

  # Cocher une case DÉTERMINISTE, même parade que `choisir!` ci-dessous.
  # #1350 — la capture, le script et la relecture vivent dans la MÊME reprise
  # partagée : la grille se re-rend à chaque `change`, donc le nœud d'à côté peut
  # mourir entre la capture et le geste. Poser `checked` est idempotent — un
  # rejeu ne coche rien deux fois.
  def cocher!(selecteur)
    sur_le_noeud_vivant!("cocher #{selecteur}") do
      el = find(selecteur, visible: :all)
      page.execute_script(
        "arguments[0].checked = true; arguments[0].dispatchEvent(new Event('change', {bubbles: true}))", el
      )
      assert el.checked?, "#{selecteur} n'est pas cochée après le geste"
    end
  end

  # Choisir un segment DÉTERMINISTE. Le radio est `sr-only` et son `<label>` est
  # un aplat de 60 px : le clic synthétique headless s'y perd par intermittence
  # (même cause que `js_fill`/`js_submit` — mesuré ici, un run sur deux laissait
  # « Facturable » alors que le test venait de cliquer « Semos »). On pose l'état
  # et on l'ATTESTE, plutôt que d'espérer qu'un clic soit arrivé.
  # #1350 — même enveloppe que `cocher!` ci-dessus, pour la même raison.
  def choisir!(selecteur_radio)
    sur_le_noeud_vivant!("choisir #{selecteur_radio}") do
      el = find(selecteur_radio, visible: :all)
      page.execute_script(
        "arguments[0].checked = true; arguments[0].dispatchEvent(new Event('change', {bubbles: true}))", el
      )
      assert el.checked?, "#{selecteur_radio} n'est pas retenu après le choix"
    end
  end

  # #1358 — la pose mobile passe par `en_mobile` : même barrière, et la fenêtre
  # est rendue au bureau même si la capture rougit.
  def capture(nom)
    dir = Rails.root.join("tmp", "screenshots")
    FileUtils.mkdir_p(dir)

    page.driver.browser.manage.window.resize_to(*ApplicationSystemTestCase::DESKTOP)
    page.execute_script("window.scrollTo(0, 0)")
    page.save_screenshot(dir.join("#{nom}-desktop.png").to_s)

    en_mobile(largeur: MOBILE_390[0], hauteur: MOBILE_390[1]) do
      page.execute_script("window.scrollTo(0, 0)")
      page.save_screenshot(dir.join("#{nom}-mobile390.png").to_s)
    end
  end
end

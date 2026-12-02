require "test_helper"

# Retour terrain du 2026-10-05 (coordination Academy) — LA VITRINE DU CALENDRIER.
#
# Tout le hub doit voir, dans le calendrier global, les séances des activités
# qu'on organise, et pouvoir filer vers la page publique de l'activité sur le
# site — sans avoir à ouvrir la coordination (inscriptions, présences, to-dos).
# Le lien vit sur l'ACTIVITÉ (le type d'activité), pas sur chaque session :
# une page par activité du catalogue (décision Michael).
class AcademyCalendarVitrineTest < ActionDispatch::IntegrationTest
  AUJOURDHUI = Time.zone.local(2026, 10, 5, 10, 0)
  PAGE = "https://www.semisto.org/formations/focus-jardin-foret"

  setup do
    travel_to AUJOURDHUI
    @hub     = hubs(:wallonie)
    @patron  = users(:one) # admin du hub, coordination
    @lecteur = users(:two) # membre du hub, invité à aucune session

    @type = @hub.training_types.create!(name: "Focus sur ton jardin-forêt", website_url: PAGE)
    @session = Project.create!(hub: @hub, name: "Focus — mars 2027", kind: "academy",
                               access: "invite_only", training_type: @type, creator: @patron)
    @session.project_memberships.create!(user: @patron)
    @seance = seance(@session, "Focus — jour 1", Time.zone.local(2026, 10, 12, 9))

    @cercle = Project.create!(hub: @hub, name: "Cercle des mardis", kind: "circle",
                              access: "all_access", creator: @patron)
    @reunion = seance(@cercle, "Réunion du cercle", Time.zone.local(2026, 10, 13, 18))
  end

  teardown { travel_back }

  def seance(projet, titre, debut)
    precedent = Current.user
    Current.user = @patron
    Current.projets_ecrivables = nil
    root = projet.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron).root_recording
    Recording.compose!(bucket: projet, creator: @patron, parent: root,
                       recordable: ScheduleEntry.new(starts_at: debut, ends_at: debut + 8.hours),
                       title: titre)
  ensure
    Current.user = precedent
    Current.projets_ecrivables = nil
  end

  def bulle_de(rec) = css_select("template[data-bubble-id='#{rec.id}']").first

  test "un membre non invité voit la séance d'une session, avec le lien vers la page de l'activité" do
    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10")
    assert_response :success

    bulle = bulle_de(@seance)
    assert bulle, "la séance d'une session sur invitation figure dans le calendrier du hub"
    lien = bulle.css("[data-testid=bubble-website]").first
    assert lien, "la bulle propose la page web de l'activité"
    assert_equal PAGE, lien["href"]
    assert_equal "_blank", lien["target"]
    assert_equal I18n.t("ui.cal_hub_website"), lien.text.strip

    # La coordination reste fermée au non-invité : pas de « Ouvrir ».
    assert_empty bulle.css("[data-testid=bubble-open]")

    # Un événement hors Academy n'a pas de lien vers le site, et s'ouvre.
    assert_empty bulle_de(@reunion).css("[data-testid=bubble-website]")
    assert bulle_de(@reunion).css("[data-testid=bubble-open]").any?
  end

  # « Fermer Academy » (choix de Michael, 2026-10-05) : une session n'est plus
  # lisible par tout le hub. Exception à « pas de projet secret » (#1170), qui
  # vaut toujours pour les autres types de projet.
  test "une session Academy est fermée au non-invité, le reste du hub reste ouvert" do
    assert_not Project.readable_in_hub(@lecteur, @hub).exists?(@session.id)
    assert_not Project.openable_by(@lecteur, @hub).exists?(@session.id)
    assert Project.readable_in_hub(@lecteur, @hub).exists?(@cercle.id)
    assert Project.readable_in_hub(@patron, @hub).exists?(@session.id), "la coordination lit sa session"

    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get project_path(@session)
    assert_response :not_found
    get schedule_entry_path(@seance)
    assert_response :not_found
    get project_path(@cercle)
    assert_response :success
  end

  test "une session en accès à tout le hub reste lisible par tous" do
    @session.update!(access: "all_access")
    assert Project.readable_in_hub(@lecteur, @hub).exists?(@session.id)
  end

  test "les puces, l'agenda et « À venir » ne mènent pas le non-invité vers la séance" do
    sign_in_as @lecteur
    post switch_hub_path(@hub)

    get calendar_path(view: "calendar", month: "2026-10")
    assert_select "a[href='#{schedule_entry_path(@seance)}']", count: 0
    assert_select "a[href='#{schedule_entry_path(@reunion)}']"
    assert_select "[data-testid=cal-event][href=?]", PAGE

    get calendar_path(view: "agenda", month: "2026-10")
    assert_select "a[href='#{schedule_entry_path(@seance)}']", count: 0
    assert_select "[data-testid=agenda-event][href=?]", PAGE
  end

  test "la coordination garde « Ouvrir » sur ses propres séances" do
    sign_in_as @patron
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10")
    bulle = bulle_de(@seance)
    assert bulle.css("[data-testid=bubble-open]").any?
    assert bulle.css("[data-testid=bubble-website]").any?
  end

  test "sans page web sur l'activité, pas de lien" do
    @type.update!(website_url: "")
    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10")
    assert_empty bulle_de(@seance).css("[data-testid=bubble-website]")
  end

  # Durcissement : une adresse enregistrée avant la règle (reprise, ancienne
  # saisie) qui n'est pas http(s) ne devient un lien ni dans la bulle du
  # calendrier, ni sur la page v1 de l'activité.
  test "une adresse ancienne hors http(s) n'est un lien ni dans la bulle ni sur la page de l'activité" do
    TrainingType.where(id: @type.id).update_all([ "website_url = ?", "javascript:alert(1)" ])
    sign_in_as @lecteur
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10")
    assert_empty bulle_de(@seance).css("[data-testid=bubble-website]")
    assert_no_match(/javascript:alert/, response.body)

    InterfaceGrant.create!(user: @patron, interface: "academio", hub: @hub)
    sign_in_as @patron
    post switch_hub_path(@hub)
    get academio_activity_path(@type)
    assert_response :success
    assert_select "a[href^='javascript']", 0
    assert_select "a", text: I18n.t("academio.catalogue.website"), count: 0
  end

  test "la page web se règle sur l'activité, et seule une adresse http(s) est acceptée" do
    InterfaceGrant.create!(user: @patron, interface: "academio", hub: @hub)
    sign_in_as @patron
    post switch_hub_path(@hub)

    get edit_academio_type_path(@type)
    assert_select "[data-testid=type-website-url][value=?]", PAGE

    patch academio_type_path(@type), params: { training_type: { name: @type.name, website_url: "  https://semisto.org/greffe  " } }
    assert_equal "https://semisto.org/greffe", @type.reload.website_url

    assert_not @type.update(website_url: "javascript:alert(1)")
    assert_not @type.update(website_url: "semisto.org")
  end
end

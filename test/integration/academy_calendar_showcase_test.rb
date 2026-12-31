require "test_helper"

# Retour terrain du 2026-10-05 (coordination Academy) — LA VITRINE DU CALENDRIER.
#
# Tout le hub doit voir, dans le calendrier global, les séances des activités
# qu'on organise, et pouvoir filer vers la page publique de l'activité sur le
# site — sans avoir à ouvrir la coordination (inscriptions, présences, to-dos).
# Le lien vit sur l'ACTIVITÉ (le type d'activité), pas sur chaque session :
# une page par activité du catalogue (décision Michael).
class AcademyCalendarShowcaseTest < ActionDispatch::IntegrationTest
  TODAY = Time.zone.local(2026, 10, 5, 10, 0)
  PAGE = "https://www.semisto.org/formations/focus-jardin-foret"

  setup do
    travel_to TODAY
    @hub     = hubs(:wallonie)
    @patron  = users(:one) # admin du hub, coordination
    @reader = users(:two) # membre du hub, invité à aucune session

    @type = @hub.training_types.create!(name: "Focus sur ton jardin-forêt", website_url: PAGE)
    @session = Project.create!(hub: @hub, name: "Focus — mars 2027", kind: "academy",
                               access: "invite_only", training_type: @type, creator: @patron)
    @session.project_memberships.create!(user: @patron)
    @class_session = class_session(@session, "Focus — jour 1", Time.zone.local(2026, 10, 12, 9))

    @circle = Project.create!(hub: @hub, name: "Cercle des mardis", kind: "circle",
                              access: "all_access", creator: @patron)
    @meeting = class_session(@circle, "Réunion du cercle", Time.zone.local(2026, 10, 13, 18))
  end

  teardown { travel_back }

  def class_session(project, title, start)
    previous = Current.user
    Current.user = @patron
    Current.writable_projects = nil
    root = project.install_tool!(kind: "schedule", name: "Calendrier", creator: @patron).root_recording
    Recording.compose!(bucket: project, creator: @patron, parent: root,
                       recordable: ScheduleEntry.new(starts_at: start, ends_at: start + 8.hours),
                       title: title)
  ensure
    Current.user = previous
    Current.writable_projects = nil
  end

  def bubble_of(rec) = css_select("template[data-bubble-id='#{rec.id}']").first

  test "un membre non invité voit la séance d'une session, avec le lien vers la page de l'activité" do
    sign_in_as @reader
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10", ancienne: 1)
    assert_response :success

    bubble = bubble_of(@class_session)
    assert bubble, "la séance d'une session sur invitation figure dans le calendrier du hub"
    link = bubble.css("[data-testid=bubble-website]").first
    assert link, "la bulle propose la page web de l'activité"
    assert_equal PAGE, link["href"]
    assert_equal "_blank", link["target"]
    assert_equal I18n.t("ui.cal_hub_website"), link.text.strip

    # La coordination reste fermée au non-invité : pas de « Ouvrir ».
    assert_empty bubble.css("[data-testid=bubble-open]")

    # Un événement hors Academy n'a pas de lien vers le site, et s'ouvre.
    assert_empty bubble_of(@meeting).css("[data-testid=bubble-website]")
    assert bubble_of(@meeting).css("[data-testid=bubble-open]").any?
  end

  # « Fermer Academy » (choix de Michael, 2026-10-05) : une session n'est plus
  # lisible par tout le hub. Exception à « pas de projet secret » (#1170), qui
  # vaut toujours pour les autres types de projet.
  test "une session Academy est fermée au non-invité, le reste du hub reste ouvert" do
    assert_not Project.readable_in_hub(@reader, @hub).exists?(@session.id)
    assert_not Project.openable_by(@reader, @hub).exists?(@session.id)
    assert Project.readable_in_hub(@reader, @hub).exists?(@circle.id)
    assert Project.readable_in_hub(@patron, @hub).exists?(@session.id), "la coordination lit sa session"

    sign_in_as @reader
    post switch_hub_path(@hub)
    get project_path(@session, ancienne: 1)
    assert_response :not_found
    get project_path(@circle, ancienne: 1)
    assert_response :success
  end

  test "une session en accès à tout le hub reste lisible par tous" do
    @session.update!(access: "all_access")
    assert Project.readable_in_hub(@reader, @hub).exists?(@session.id)
  end

  test "les puces, l'agenda et « À venir » ne mènent pas le non-invité vers la séance" do
    sign_in_as @reader
    post switch_hub_path(@hub)

    get calendar_path(view: "calendar", month: "2026-10", ancienne: 1)
    assert_select "a[href='#{schedule_entry_path(@class_session)}']", count: 0
    assert_select "a[href='#{schedule_entry_path(@meeting)}']"
    assert_select "[data-testid=cal-event][href=?]", PAGE

    get calendar_path(view: "agenda", month: "2026-10", ancienne: 1)
    assert_select "a[href='#{schedule_entry_path(@class_session)}']", count: 0
    assert_select "[data-testid=agenda-event][href=?]", PAGE
  end

  test "la coordination garde « Ouvrir » sur ses propres séances" do
    sign_in_as @patron
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10", ancienne: 1)
    bubble = bubble_of(@class_session)
    assert bubble.css("[data-testid=bubble-open]").any?
    assert bubble.css("[data-testid=bubble-website]").any?
  end

  test "sans page web sur l'activité, pas de lien" do
    @type.update!(website_url: "")
    sign_in_as @reader
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10", ancienne: 1)
    assert_empty bubble_of(@class_session).css("[data-testid=bubble-website]")
  end

  # Durcissement : une adresse enregistrée avant la règle (reprise, ancienne
  # saisie) qui n'est pas http(s) ne devient un lien ni dans la bulle du
  # calendrier, ni sur la page v1 de l'activité.
  test "une adresse ancienne hors http(s) n'est un lien ni dans la bulle ni sur la page de l'activité" do
    TrainingType.where(id: @type.id).update_all([ "website_url = ?", "javascript:alert(1)" ])
    sign_in_as @reader
    post switch_hub_path(@hub)
    get calendar_path(view: "calendar", month: "2026-10", ancienne: 1)
    assert_empty bubble_of(@class_session).css("[data-testid=bubble-website]")
    assert_no_match(/javascript:alert/, response.body)

    InterfaceGrant.create!(user: @patron, interface: "academio", hub: @hub)
    sign_in_as @patron
    post switch_hub_path(@hub)
    get academio_activity_path(@type)
    assert_redirected_to "/app/academy/types/#{@type.id}/sessions" # le site hors http(s) n'est pas un lien : api_my_academy_type_sessions_test
  end

  test "la page web se règle sur l'activité, et seule une adresse http(s) est acceptée" do
    InterfaceGrant.create!(user: @patron, interface: "academio", hub: @hub)
    sign_in_as @patron
    post switch_hub_path(@hub)

    patch academio_type_path(@type), params: { training_type: { name: @type.name, website_url: "  https://semisto.org/greffe  " } }
    assert_equal "https://semisto.org/greffe", @type.reload.website_url

    assert_not @type.update(website_url: "javascript:alert(1)")
    assert_not @type.update(website_url: "semisto.org")
  end
end

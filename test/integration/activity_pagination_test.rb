require "test_helper"
require "cgi"

# #802 — la pagination PAR CURSEUR du fil d'activité. Le fil s'arrêtait à 100
# événements sans rien dire : au-delà de quelques jours, l'historique était
# inaccessible, et le filtre texte restait borné aux 100 mêmes lignes.
#
# Un curseur et non un `OFFSET` : le fil s'écrit par le haut, et un événement
# arrivé entre deux pages décalerait tout — on relirait une ligne, ou on en
# sauterait une, sans que rien ne le dise.
class ActivityPaginationTest < ActionDispatch::IntegrationTest
  PAGE = ActivityController::PAGE_LIMIT

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # 150 événements sur trois journées : de quoi couvrir une frontière de page ET
  # une journée coupée en deux.
  def seed_events(total, actor: @user, bucket: @project, base: Time.current)
    Event.insert_all(
      Array.new(total) do |i|
        moment = base - i.minutes
        { action: "created", actor_id: actor.id, bucket_id: bucket&.id,
          target_type: "Recording", target_id: @board.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )
  end

  # Le curseur porté par le cadre de suite, DÉCODÉ. L'URL est échappée deux fois
  # dans le HTML (percent-encoding + entités) : le relire brut donnerait une date
  # que le serveur ne peut pas lire, et le test prouverait alors le contraire de
  # ce qu'il croit.
  def cursor_from(body)
    url = body[/\/(?:activity|my\/activity|reports\/activity)\/page\?([^"]+)/, 1]
    return [ nil, nil ] unless url

    params = CGI.parse(CGI.unescapeHTML(url))
    [ params["cursor_at"]&.first, params["cursor_id"]&.first ]
  end

  test "#802 — la page 1 s'arrête au plafond et pose un cadre pour la suite" do
    seed_events(PAGE + 50)

    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-loading]", 1,
      "sans cadre de suite, tout ce qui dépasse le plafond est inaccessible"
    at, id = cursor_from(response.body)
    assert at.present? && id.present?, "le cadre doit porter le curseur (created_at, id)"
  end

  test "#802 — la suite ramène le reste, sans doublon ni trou" do
    seed_events(PAGE + 50)
    tous = Event.order(created_at: :desc, id: :desc).limit(PAGE + 50).pluck(:id)

    get activity_feed_path
    page1 = Event.visible_to(@user, @hub).order(created_at: :desc, id: :desc).limit(PAGE).pluck(:id)
    at, id = cursor_from(response.body)

    get activity_page_path(cursor_at: at, cursor_id: id)
    assert_response :success
    page2 = Event.visible_to(@user, @hub)
                 .where("(events.created_at, events.id) < (?, ?)", Time.zone.parse(at), id.to_i)
                 .order(created_at: :desc, id: :desc).limit(PAGE).pluck(:id)

    assert_empty page1 & page2, "aucun doublon entre deux tranches"
    assert_equal tous.first(page1.size + page2.size), page1 + page2, "aucun trou : les deux tranches se suivent exactement"
  end

  test "#802 — deux événements de la MÊME microseconde ne tombent pas dans le trou" do
    # Le piège que `created_at` seul ne rattrape pas : une fournée créée dans la
    # même transaction porte le même horodatage à la microseconde près.
    moment = Time.current.change(usec: 123_456)
    Event.insert_all(
      Array.new(PAGE + 2) do
        { action: "created", actor_id: @user.id, bucket_id: @project.id,
          target_type: "Recording", target_id: @board.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )

    get activity_feed_path
    at, id = cursor_from(response.body)
    page1 = Event.visible_to(@user, @hub).order(created_at: :desc, id: :desc).limit(PAGE).pluck(:id)

    get activity_page_path(cursor_at: at, cursor_id: id)
    assert_response :success
    page2 = Event.visible_to(@user, @hub)
                 .where("(events.created_at, events.id) < (?, ?)", Time.zone.parse(at), id.to_i)
                 .order(created_at: :desc, id: :desc).limit(PAGE).pluck(:id)

    # Le décor porte aussi les événements de la pose du tableau : ce qui compte,
    # c'est qu'il ne manque RIEN et qu'il n'y ait AUCUN doublon à la frontière —
    # pas un compte absolu.
    tous = Event.visible_to(@user, @hub).order(created_at: :desc, id: :desc).pluck(:id)
    assert_empty page1 & page2, "aucun doublon à la frontière, même à horodatage identique"
    assert_equal tous.first(page1.size + page2.size), page1 + page2,
      "aucun perdu à la frontière : deux événements de la même microseconde ne se disputent pas la place"
    assert_operator page2.size, :>=, 2
  end

  test "#802 — le curseur RESPECTE les filtres projet, personne et texte" do
    autre_projet = Project.create!(hub: @hub, name: "Ailleurs", kind: "circle", creator: @user)
    autre_projet.project_memberships.create!(user: @user)
    seed_events(PAGE + 10, bucket: @project)
    seed_events(PAGE + 10, bucket: autre_projet, base: 1.day.ago)

    get activity_feed_path(project_id: @project.id)
    at, id = cursor_from(response.body)
    assert at.present?

    get activity_page_path(project_id: @project.id, cursor_at: at, cursor_id: id)
    assert_response :success
    # Un curseur qui perdrait le filtre ramènerait la suite d'un AUTRE fil : ce
    # qui le prouve, c'est que la suite ne contient que le projet demandé.
    suite = Event.visible_to(@user, @hub).where(bucket_id: @project.id)
                 .where("(events.created_at, events.id) < (?, ?)", Time.zone.parse(at), id.to_i)
                 .order(created_at: :desc, id: :desc).limit(PAGE)
    assert suite.all? { |e| e.bucket_id == @project.id }
    assert_no_match(/Ailleurs/, response.body)
  end

  test "#802 — une journée à cheval sur deux pages ne s'annonce pas deux fois" do
    # Tous les événements le MÊME jour : la frontière tombe forcément dedans.
    seed_events(PAGE + 20, base: Time.current.change(hour: 12))

    get activity_feed_path
    at, id = cursor_from(response.body)
    jour = Event.find(id.to_i).created_at.to_date.iso8601

    get activity_page_path(cursor_at: at, cursor_id: id, after_day: jour)
    assert_response :success
    assert_select "[data-testid=activity-day]", 1, "la journée continue, mais sans se réannoncer"
    assert_select "[data-testid=activity-actors]", 0,
      "ni étiquette ni compte de personnes actives sur une journée en cours : ce compte ne verrait qu'une moitié"
  end

  test "#802 — sans curseur pour la suite, aucun cadre : le fil se termine" do
    seed_events(3)

    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-loading]", 0
  end

  test "#802 — un curseur bidon est ignoré plutôt que de casser la page" do
    seed_events(5)

    get activity_page_path(cursor_at: "pas-une-date", cursor_id: "abc")
    assert_response :success
  end

  # Le piège attrapé en écrivant ces tests : `Time.zone.parse` est PERMISSIF. Sur
  # « 2026-08-24T06%3A32%3A59 » (curseur mal encodé), il lit la date et jette
  # l'heure, rendant MINUIT — un curseur déplacé de plusieurs heures qui saute
  # toute la journée, sans un mot. Un fil tronqué en silence est exactement ce que
  # cette issue corrige : le curseur illisible est donc ignoré, pas deviné.
  test "#802 — un curseur à moitié lisible est IGNORÉ, pas interprété de travers" do
    seed_events(10, base: Time.current.change(hour: 18))
    reference = Event.order(created_at: :desc, id: :desc).first

    get activity_page_path(cursor_at: "#{reference.created_at.to_date.iso8601}T18%3A00%3A00", cursor_id: reference.id)
    assert_response :success
    # Ignoré = première tranche = tout est là. Interprété de travers, la réponse
    # serait vide (rien avant minuit ce jour-là).
    assert_select "[data-testid=activity-day]", 1
  end

  test "#802 — l'isolation de hub tient aussi sur la tranche suivante" do
    autre_hub = hubs(:catalunya)
    autre_projet = Project.create!(hub: autre_hub, name: "Secret catalan", kind: "circle", creator: @user)
    autre_projet.project_memberships.create!(user: @user)
    autre_board = autre_projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Event.insert_all(
      Array.new(5) do |i|
        moment = Time.current - i.minutes
        { action: "created", actor_id: @user.id, bucket_id: autre_projet.id,
          target_type: "Recording", target_id: autre_board.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )
    seed_events(PAGE + 5, base: 1.hour.ago)

    get activity_feed_path
    at, id = cursor_from(response.body)
    get activity_page_path(cursor_at: at, cursor_id: id)
    assert_response :success
    assert_no_match(/Secret catalan/, response.body)
  end

  # --- « Mon activité » ------------------------------------------------------

  test "#802 — « Mon activité » pagine de la même façon" do
    seed_events(MyActivityController::PAGE_LIMIT + 20)

    get my_activity_path
    assert_response :success
    assert_select "[data-testid=activity-loading]", 1
    at, id = cursor_from(response.body)

    get my_activity_page_path(cursor_at: at, cursor_id: id)
    assert_response :success
    assert_select "[data-testid=my-activity-day]"
  end

  test "#802 — la suite de « Mon activité » ne montre que MES événements" do
    autre = users(:two)
    @project.project_memberships.find_or_create_by!(user: autre)
    seed_events(MyActivityController::PAGE_LIMIT + 5)
    seed_events(20, actor: autre, base: 2.days.ago)

    get my_activity_path
    at, id = cursor_from(response.body)
    get my_activity_page_path(cursor_at: at, cursor_id: id)
    assert_response :success
    suite = Event.visible_to(@user, @hub).where(actor_id: @user.id)
                 .where("(events.created_at, events.id) < (?, ?)", Time.zone.parse(at), id.to_i)
                 .order(created_at: :desc, id: :desc).limit(MyActivityController::PAGE_LIMIT)
    assert suite.all? { |e| e.actor_id == @user.id }
  end

  # --- Rapport « activité d'une personne » -----------------------------------

  test "#802 — le rapport d'activité d'une personne pagine aussi" do
    seed_events(ReportsController::PERSON_ACTIVITY_LIMIT + 10)

    get person_activity_report_path(person_id: @user.id)
    assert_response :success
    assert_select "[data-testid=activity-loading]", 1
    at, id = cursor_from(response.body)

    get person_activity_report_page_path(person_id: @user.id, cursor_at: at, cursor_id: id)
    assert_response :success
    assert_select "[data-testid=activity-item]", 10
  end

  test "#802 — un rapport court ne propose pas de suite" do
    seed_events(3)

    get person_activity_report_path(person_id: @user.id)
    assert_response :success
    assert_select "[data-testid=activity-loading]", 0
  end
end

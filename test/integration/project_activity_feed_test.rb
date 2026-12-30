require "test_helper"
require "cgi"

# ISC-908 (#1038) — LE FIL D'ACTIVITÉ DE LA PAGE D'UN PROJET.
#
# Michael : « exactement la même vue que ce qu'on a sur la page "Activité"
# globale, mais filtré sur ce projet ». Ce banc ne vérifie donc pas qu'un fil
# s'affiche — il vérifie que c'est LE MÊME. La probe centrale compare les deux
# rendus nœud par nœud : si un jour quelqu'un recopie le moteur ou le partiel,
# les deux fils divergeront et cette comparaison rougira avant l'écran.
class ProjectActivityFeedTest < ActionDispatch::IntegrationTest
  PAGE = ActivityController::PAGE_LIMIT

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording

    @autre_projet = Project.create!(hub: @hub, name: "Pépinière", kind: "circle", creator: @user)
    @autre_projet.project_memberships.find_or_create_by!(user: @user)
    @autre_board = @autre_projet.install_tool!(kind: "message_board", name: "Nouvelles", creator: @user).root_recording
  end

  # Des événements posés en base directement : le fil se lit, il ne se fabrique
  # pas — et 150 gestes réels coûteraient une minute par test.
  def seed(total, bucket:, target:, base: Time.current)
    Event.insert_all(
      Array.new(total) do |i|
        moment = base - i.minutes
        { action: "created", actor_id: @user.id, bucket_id: bucket.id,
          target_type: "Recording", target_id: target.id, details: {},
          created_at: moment, updated_at: moment }
      end
    )
  end

  # Le texte des journées rendues, normalisé — la matière que les deux écrans
  # doivent avoir en commun.
  def journees_de(body)
    Nokogiri::HTML5(body).css("[data-testid=activity-day]").map { |n| n.text.squish }
  end

  def cursor_from(body)
    url = body[/\/projects\/\d+\/activity\/page\?([^"]+)/, 1]
    return [ nil, nil ] unless url

    params = CGI.parse(CGI.unescapeHTML(url))
    [ params["cursor_at"]&.first, params["cursor_id"]&.first ]
  end

  # ── La page du projet pose le cadre, et ne charge rien ────────────────────
  test "ISC-908 — la page du projet pose un cadre PARESSEUX sous les outils" do
    seed(3, bucket: @project, target: @board)

    get project_path(@project, ancienne: 1)
    assert_response :success
    frame = css_select("turbo-frame#projet-activite").sole
    assert_equal project_activity_path(@project), frame["src"],
      "le cadre doit porter l'URL de l'activité du projet"
    assert_equal "lazy", frame["loading"],
      "sans `loading=lazy`, la page du projet paierait le fil avant d'afficher ses outils"
    # Et la page elle-même ne rend AUCUNE journée : c'est tout l'intérêt.
    assert_empty journees_de(response.body),
      "le fil ne doit pas être rendu par `projects#show` — il arrive par le cadre"
  end

  # LA MESURE, en requêtes plutôt qu'en millisecondes. Un chronomètre sur ce
  # poste mesure surtout la charge des autres sessions ; le nombre de requêtes
  # SQL touchant `events`, lui, ne bouge pas avec le bruit. Zéro veut dire
  # exactement ce que le critère demande : la page des outils ne paie pas le fil.
  test "ISC-908 — `projects#show` n'interroge PAS la table des événements" do
    seed(300, bucket: @project, target: @board)

    queries = []
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, payload|
      queries << payload[:sql]
    end
    get project_path(@project, ancienne: 1)
    ActiveSupport::Notifications.unsubscribe(subscription)

    assert_response :success
    on_events = queries.grep(/\bFROM "events"\b/)
    assert_empty on_events,
      "le rendu des outils ne doit lire aucun événement — le fil est paresseux (#{on_events.size} requête(s))"
  end

  # ── LA PROBE CENTRALE : le même fil, exactement ───────────────────────────
  test "ISC-908 — le fil du projet rend LES MÊMES journées que le fil global filtré sur ce projet" do
    base = Time.current.change(hour: 14)
    seed(4, bucket: @project, target: @board, base: base)
    seed(3, bucket: @project, target: @board, base: base - 2.days)
    seed(5, bucket: @autre_projet, target: @autre_board, base: base - 1.day)

    get activity_feed_path(project_id: @project.id)
    assert_response :success
    global = journees_de(response.body)

    get feed_project_activity_path(@project)
    assert_response :success
    project = journees_de(response.body)

    assert global.any?, "le montage doit produire au moins une journée, sinon la comparaison ne prouve rien"
    assert_equal global, project,
      "le fil du projet doit être EXACTEMENT le fil global filtré sur ce projet"
  end

  test "ISC-908 — l'activité d'un AUTRE projet n'entre jamais dans le fil" do
    seed(2, bucket: @project, target: @board)
    seed(2, bucket: @autre_projet, target: @autre_board)

    get feed_project_activity_path(@project)
    assert_response :success
    assert_match "Cercle IT", response.body
    assert_no_match(/Pépinière/, response.body,
      "un événement d'un autre projet n'a rien à faire dans le fil de celui-ci")
  end

  # ── Pagination par curseur ────────────────────────────────────────────────
  test "ISC-908 — la première tranche s'arrête au plafond et pose un cadre pour la suite" do
    seed(PAGE + 30, bucket: @project, target: @board)

    get feed_project_activity_path(@project)
    assert_response :success
    assert_select "[data-testid=activity-loading]", 1
    at, id = cursor_from(response.body)
    assert at.present? && id.present?, "le cadre de suite doit porter le curseur (created_at, id)"
  end

  test "ISC-908 — la suite ramène le reste, sans doublon ni trou" do
    seed(PAGE + 30, bucket: @project, target: @board)
    all = Event.where(bucket_id: @project.id).order(created_at: :desc, id: :desc).pluck(:id)

    get feed_project_activity_path(@project)
    at, id = cursor_from(response.body)
    tranche1 = all.first(PAGE)

    get page_project_activity_path(@project, cursor_at: at, cursor_id: id)
    assert_response :success
    tranche2 = Event.where(bucket_id: @project.id)
                    .where("(events.created_at, events.id) < (?, ?)", Time.zone.parse(at), id.to_i)
                    .order(created_at: :desc, id: :desc).limit(PAGE).pluck(:id)

    assert_empty tranche1 & tranche2, "aucun doublon entre deux tranches"
    assert_equal all.first(tranche1.size + tranche2.size), tranche1 + tranche2,
      "aucun trou : les deux tranches se suivent exactement"
    assert_select "[data-testid=activity-day]", minimum: 1
  end

  test "ISC-908 — la suite reste bornée au projet, curseur forgé compris" do
    base = Time.current.change(hour: 12)
    seed(PAGE + 10, bucket: @project, target: @board, base: base)
    # Un gros paquet d'événements de l'AUTRE projet dans la même fenêtre : si la
    # borne au bucket se perdait dans la tranche suivante, ils y remonteraient.
    seed(50, bucket: @autre_projet, target: @autre_board, base: base)

    get feed_project_activity_path(@project)
    at, id = cursor_from(response.body)
    get page_project_activity_path(@project, cursor_at: at, cursor_id: id)
    assert_response :success
    assert_no_match(/Pépinière/, response.body,
      "la suite d'un fil borné doit être la suite de CE fil-là")
  end

  # ── État vide ─────────────────────────────────────────────────────────────
  test "ISC-908 — un projet neuf rend l'état vide du registre" do
    new = Project.create!(hub: @hub, name: "Tout neuf", kind: "circle", creator: @user)
    new.project_memberships.find_or_create_by!(user: @user)
    Event.where(bucket_id: new.id).delete_all

    get feed_project_activity_path(new)
    assert_response :success
    assert_select "[data-testid=project-activity-empty]", 1
    assert_select "[data-testid=activity-day]", 0
  end

  # ── Isolation ─────────────────────────────────────────────────────────────
  test "ISC-908 — un membre du hub NON membre d'un projet sur invitation n'atteint pas le fil" do
    @project.update!(access: "invite_only")
    outside = users(:two) # membre simple du hub, pas du projet
    sign_in_as outside
    post switch_hub_path(@hub)

    get feed_project_activity_path(@project)
    assert_response :not_found

    get page_project_activity_path(@project, cursor_at: Time.current.iso8601(6), cursor_id: 1)
    assert_response :not_found
  end

  test "ISC-908 — le fil d'un projet d'un AUTRE hub répond 404" do
    elsewhere = hubs(:catalunya)
    project_elsewhere = Project.create!(hub: elsewhere, name: "Bosc", kind: "circle", creator: @user)
    # On reste sur le hub wallon : le projet catalan n'existe pas d'ici.
    get feed_project_activity_path(project_elsewhere)
    assert_response :not_found
  end

  test "ISC-908 — un projet à la corbeille n'a plus de fil" do
    @project.update!(status: "trashed")
    get feed_project_activity_path(@project)
    assert_response :not_found
  end

  # ── Non-régression de l'écran global ──────────────────────────────────────
  #
  # L'issue interdit de le modifier. Il a pourtant CHANGÉ de code — son SQL, sa
  # tranche et son encart de pointage sont partis vivre dans `ActivityDays`, pour
  # que la page du projet les réutilise au lieu de les recopier. Ce qui suit
  # prouve que le déménagement n'a rien changé à ce qu'il rend.
  test "ISC-908 — l'écran global est inchangé, filtre par projet compris" do
    base = Time.current.change(hour: 9)
    seed(3, bucket: @project, target: @board, base: base)
    seed(2, bucket: @autre_projet, target: @autre_board, base: base)

    # Les assertions portent sur les JOURNÉES rendues, pas sur le corps entier :
    # les deux noms de projets vivent aussi dans le sélecteur de filtre, qui ne
    # dit rien de ce que le fil montre.
    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-filter]", 1
    thread = journees_de(response.body).join(" ")
    assert_includes thread, "Cercle IT"
    assert_includes thread, "Pépinière"

    get activity_feed_path(project_id: @project.id)
    assert_response :success
    thread = journees_de(response.body).join(" ")
    assert_includes thread, "Cercle IT"
    refute_includes thread, "Pépinière", "le filtre projet de l'écran global doit toujours filtrer"

    get activity_feed_path(q: "Pépinière")
    assert_response :success
    thread = journees_de(response.body).join(" ")
    assert_includes thread, "Pépinière"
    refute_includes thread, "Cercle IT", "le filtre texte de l'écran global doit toujours filtrer"
  end
end

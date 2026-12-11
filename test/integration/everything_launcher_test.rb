require "test_helper"

# #772 (ISC-628) — « La totale » devient le LANCEUR à quatre cartes de Basecamp,
# et son contenu vit derrière elles.
#
# Ce que ces tests gardent en priorité : quatre nouveaux écrans, c'est quatre
# nouvelles portes. Chacune doit refuser ce que l'ancienne page refusait.
class EverythingLauncherTest < ActionDispatch::IntegrationTest
  ECRANS = %w[messages files tasks comments].freeze

  setup do
    # `two` est membre NON-admin : le filtrage par accès projet est donc
    # réellement exercé (un admin le contourne dans `Recording.visible_to`).
    @user = users(:two)
    @admin = users(:one)
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Verger de Yvoir", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
  end

  def chemins = ECRANS.map { |k| send("everything_#{k}_path", ancienne: 1) }

  # ── Le lanceur ─────────────────────────────────────────────────────────────

  test "la carte entière est un lien, focusable au clavier" do
    get everything_path(ancienne: 1)
    assert_select "[data-testid=everything-launcher] > a.tn-launch-card", 4,
      "la carte EST le lien — pas une div avec un lien dedans"
    # Une icône par carte, et un titre.
    ECRANS.each do |key|
      assert_select "[data-testid=everything-card-#{key}] .tn-launch-card__icon svg", 1
      assert_select "[data-testid=everything-card-#{key}] h2", 1
    end
  end

  test "la grille se replie au lieu de déborder" do
    get everything_path(ancienne: 1)
    classes = css_select("[data-testid=everything-launcher]").first["class"].to_s
    assert_includes classes, "flex-wrap", "le relevé dit un flex qui SE REPLIE, pas une grille figée"
    assert_includes classes, "gap-2"
  end

  # ── Les quatre portes ──────────────────────────────────────────────────────

  test "un projet inaccessible ne fuit sur AUCUN des quatre écrans" do
    prive = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @admin, access: "invite_only")
    prive.project_memberships.find_or_create_by!(user: @admin)
    # #1170 — le décor est écrit par @admin, membre du cercle fermé ; la personne
    # connectée, elle, ne l'est pas, et c'est ce que le banc éprouve.
    ecrire_en_tant_que(@admin) { remplir!(prive, @admin, "SECRET") }

    chemins.each do |chemin|
      get chemin
      assert_response :success
      assert_no_match(/SECRET/, response.body, "fuite sur #{chemin}")
    end
  end

  test "un autre hub ne fuit sur AUCUN des quatre écrans" do
    Membership.find_or_create_by!(user: @user, hub: @autre_hub).update_column(:role, "member")
    ailleurs = Project.create!(hub: @autre_hub, name: "Bosc Català", kind: "circle", creator: @user)
    ailleurs.project_memberships.find_or_create_by!(user: @user)
    remplir!(ailleurs, @user, "CATALAN")

    chemins.each do |chemin|
      get chemin
      assert_response :success
      assert_no_match(/CATALAN/, response.body, "fuite inter-hub sur #{chemin}")
    end
  end

  # ── Chaque écran a SA limite (E3) ──────────────────────────────────────────

  test "chaque écran porte sa propre limite" do
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    (EverythingController::PER_GROUP_LIMIT + 10).times do |i|
      Recording.compose!(bucket: @projet, creator: @user, parent: board,
                         recordable: Message.new, title: "Message #{i}")
    end

    get everything_messages_path(ancienne: 1)
    assert_select "[data-testid=everything-row]", EverythingController::PER_GROUP_LIMIT,
      "la limite est celle de l'écran, appliquée à sa seule requête"
  end

  # ── E5 : aucun libellé anglais titleizé, aucune icône de repli ─────────────
  #
  # Le test ITÈRE sur les types réels de la spine, pas sur une liste écrite à la
  # main : c'est ce qui l'empêche de vieillir en silence — le défaut d'origine
  # était précisément un type ajouté sans que personne ne mette la table à jour.
  test "aucun type agrégé ne retombe sur le nom de sa classe anglaise titleizé" do
    # Le critère est la PRÉSENCE de la clé, pas la différence entre le libellé et
    # le titleize anglais. Première version écrite ainsi, et elle accusait à tort
    # « Message » et « Document » : ces mots-là sont identiques en français, et
    # leur traduction existe bel et bien. Le défaut E5 n'a jamais été « le
    # libellé ressemble à l'anglais » — c'était « il n'y a pas de libellé, donc
    # `default: titleize` parle à sa place, en silence ».
    manquants = EverythingController::AGGREGATED_TYPES.reject do |type|
      I18n.exists?("search.types.#{type.underscore}")
    end
    assert_empty manquants, <<~MSG
      Ces types agrégés n'ont aucun libellé FR : l'écran rendrait leur nom de
      classe anglais titleizé (« #{manquants.first.to_s.titleize} ») sans un mot.
      Types : #{manquants.join(', ')}.
      Remède : `search.types.<type>` dans config/locales/fr.yml.
    MSG
  end

  test "aucun type agrégé ne retombe sur l'icône « lien externe »" do
    replis = EverythingController::AGGREGATED_TYPES.reject { |type| SearchHelper::RECORDABLE_ICON.key?(type) }
    assert_empty replis, <<~MSG
      Ces types agrégés n'ont pas d'icône et retomberaient en silence sur
      « external_link » : #{replis.join(', ')}.
      Remède : `RECORDABLE_ICON` dans app/helpers/search_helper.rb.
    MSG
  end

  # Les quatre cartes du lanceur portent, elles aussi, une icône réelle.
  test "chaque carte du lanceur a une icône déclarée, pas un repli" do
    EverythingController::SCREENS.map(&:first).each do |key|
      nom = EverythingController::SCREEN_ICON.fetch(key)
      assert ApplicationHelper::NAV_ICONS.key?(nom), "l'icône de la carte « #{key} » (#{nom}) n'existe pas"
    end
  end

  # UN GLYPHE DISTINCT PAR CARTE. Vu en capture, pas en lecture : en dérivant
  # l'icône du type agrégé, « Tous les messages » et « Tous les commentaires »
  # sortaient avec la MÊME bulle — `RECORDABLE_ICON` fait pointer `Message` et
  # `Comment` sur `message_board`. Quatre cartes dont deux se ressemblent, ce
  # n'est plus un lanceur. Même règle que la My Bar, même banc.
  test "un glyphe DISTINCT par carte du lanceur" do
    get everything_path(ancienne: 1)
    glyphes = EverythingController::SCREENS.map(&:first).map do |key|
      css_select("[data-testid=everything-card-#{key}] .tn-launch-card__icon svg").sole.inner_html
    end
    assert_equal glyphes.size, glyphes.uniq.size, "deux cartes du lanceur portent le même dessin"
  end

  # ── La barre permanente remonte à « La totale » ────────────────────────────

  test "chaque écran porte l'ancêtre « La totale »" do
    chemins.each do |chemin|
      get chemin
      assert_select "[data-testid=perma-toolbar] a[href=?]", everything_path(ancienne: 1), { minimum: 1 },
        "depuis #{chemin}, on doit pouvoir remonter au lanceur"
    end
  end

  # ── L'API n'est pas emportée ───────────────────────────────────────────────

  test "l'API everything répond comme avant" do
    board = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    Recording.compose!(bucket: @projet, creator: @user, parent: board,
                       recordable: Message.new, title: "Vu par l'API")
    token = ApiToken.create!(hub: @hub, user: @user, name: "test-772")

    get "/api/v1/everything", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :success
    assert_match "Vu par l'API", response.body
  end

  private

  # Un message, un document, une tâche et un commentaire — de quoi peupler les
  # quatre écrans d'un coup, pour qu'un test d'accès les éprouve tous.
  def remplir!(projet, auteur, marqueur)
    board = projet.install_tool!(kind: "message_board", name: "Annonces", creator: auteur).root_recording
    message = Recording.compose!(bucket: projet, creator: auteur, parent: board,
                                 recordable: Message.new, title: "#{marqueur} message")
    message.comment!(creator: auteur, body: "<div>#{marqueur} commentaire</div>")

    vault = projet.install_tool!(kind: "vault", name: "Docs", creator: auteur).root_recording
    Recording.compose!(bucket: projet, creator: auteur, parent: vault,
                       recordable: Document.new, title: "#{marqueur} document")

    todoset = projet.install_tool!(kind: "todoset", name: "À faire", creator: auteur).root_recording
    liste = Recording.compose!(bucket: projet, creator: auteur, parent: todoset,
                               recordable: Todolist.new, title: "#{marqueur} liste")
    Recording.compose!(bucket: projet, creator: auteur, parent: liste,
                       recordable: Todo.new, title: "#{marqueur} tâche")
  end
end

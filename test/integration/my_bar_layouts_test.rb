require "test_helper"

# #1257 (ISC-1277→1285) — LA MY BAR SUR TOUTES LES LENTILLES.
#
# La barre du bas — Mes tâches, Mes événements, Bookmarks, Mon activité, Mes
# notes, Brouillons, Pings, Pointage, le menu du compte — n'existait que dans
# `layouts/application`, c'est-à-dire dans la seule lentille Projecto. Qui
# passait sa journée dans Administratio ou Academio n'avait plus accès à ses
# tâches, ses notes ni son pointage sans repasser d'abord par Projecto.
#
# Ce banc tient les DEUX bords de la décision :
#   · elle est sur CHAQUE lentille de la constellation, une fois et une seule
#     (probe de complétude — une lentille ajoutée demain est couverte sans
#     qu'on écrive une ligne) ;
#   · elle n'est NULLE PART ailleurs (éditeur plein écran, mur de projection,
#     portail membres, écrans publics) — sinon le prochain qui « uniformise les
#     shells » l'y mettra par symétrie.
class MyBarLayoutsTest < ActionDispatch::IntegrationTest
  # ISC-1282 — les layouts où la barre n'entre PAS, et la raison de chacun.
  # La My Bar appartient à l'application interne : c'est le lanceur du travail
  # PERSONNEL d'un membre du hub.
  LAYOUTS_SANS_BARRE = {
    "editor" => "l'éditeur de conception plein écran — on y travaille sur un plan, pas dans l'app",
    "my_semisto" => "le portail membres — ce n'est pas l'app interne",
    "my_semisto_auth" => "la connexion du portail membres",
    "public" => "les écrans publics, sans utilisateur connecté",
    "welcome" => "l'accueil hors connexion"
  }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
  end

  # Tout ouvrir : la probe doit ATTEINDRE chaque lentille, sinon elle mesurerait
  # la garde d'accès et non la présence de la barre.
  def sign_in_partout
    @user.update!(superadmin: true) # /network
    InterfaceGrant::HUB_INTERFACES.each do |key|
      next unless Interface::SHELLS.include?(key)
      InterfaceGrant.find_or_create_by!(user: @user, interface: key, hub: @hub)
    end
    InterfaceGrant::GLOBAL_INTERFACES.each do |key|
      next unless Interface::SHELLS.include?(key)
      InterfaceGrant.find_or_create_by!(user: @user, interface: key, hub: nil)
    end
    sign_in_as @user
    post switch_hub_path(@hub) # Current.hub déterministe
  end

  # L'écran RACINE d'une lentille, redirections suivies (plusieurs lentilles
  # atterrissent sur leur premier écran : /conceptio → /conceptio/designs).
  # Une lentille dont la racine mène à l'app React (v2) se mesure sur un écran
  # v1 encore servi : la barre est celle des écrans Rails.
  # Réseau : la table des hubs et la liste des savoirs de Nova sont en React ;
  # l'édition d'un savoir global reste un écran v1 (voir `ecran_v1`).
  # Contacto et Academio : leurs pages de lecture mènent à React ; l'écran v1
  # encore servi est l'édition d'une fiche de contact (Contacto) et, pour Academio,
  # les Documents (le coffre du pôle, lu en `?ancienne=1`). Projecto :
  # l'accueil des projets mène à React, sa page v1 se lit en `?ancienne=1`.
  def ecran_v1(key)
    return root_path(ancienne: 1) if key == "projecto" # l'accueil des projets est l'écran React : sa page v1 se lit en ?ancienne=1
    return edit_network_nova_skill_path(NovaSkill.create!(hub: nil, title: "Savoir de sonde", body: "<p>Un savoir.</p>"), ancienne: 1) if key == "network"
    return "/administratio/deadlines?ancienne=1" if key == "administratio"
    return edit_contacto_contact_path(@hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Sonde"), ancienne: 1) if key == "contacto"
    return academio_documents_path(ancienne: 1) if key == "academio"

    Interface.path(key)
  end
  # Une lentille entièrement en v2 (`Interface::SPA_SHELLS`, Finances depuis F8)
  # n'a plus d'écran Rails : la My Bar y est celle de l'app React.
  LENTILLES_RAILS = (Interface::SHELLS - Interface::SPA_SHELLS).freeze

  def ouvrir_lentille(key)
    get ecran_v1(key)
    follow_redirect! while response.redirect?
    assert_response :success, "#{key} : écran racine inatteignable"
    return if key == "projecto"
    assert request.path.start_with?(Interface.path(key)),
      "#{key} : la garde a renvoyé vers #{request.path} — la probe mesurerait Projecto, pas #{key}"
  end

  # ── ISC-1283 · la probe de complétude ──────────────────────────────────────

  test "chaque lentille de la constellation porte la My Bar, une fois et une seule" do
    sign_in_partout
    manquantes = []
    doublons = []

    LENTILLES_RAILS.each do |key|
      ouvrir_lentille key
      barres = css_select("footer.tn-my-bar").size
      manquantes << key if barres.zero?
      doublons << "#{key} (#{barres})" if barres > 1
    end

    assert_empty manquantes,
      "ces lentilles n'ont pas la My Bar : #{manquantes.join(', ')} — leur layout doit rendre " \
      "`shared/my_bar`, sinon on n'y accède ni à ses tâches, ni à ses notes, ni à son pointage"
    assert_empty doublons,
      "barre rendue plusieurs fois : #{doublons.join(', ')} — deux barres empilées, " \
      "et le partial est rendu deux fois par le même shell"
  end

  # ISC-1278 — la barre ne suffit pas seule : trois éléments vivent HORS du
  # `<footer>` et sont indispensables à ses onglets. Les oublier donne une barre
  # qui s'affiche et ne fait rien — c'est exactement le défaut qu'on aurait
  # obtenu en recopiant le seul `<footer>` dans le second layout.
  test "sur chaque lentille, la barre arrive avec ce qui la fait fonctionner" do
    sign_in_partout
    infirmes = Hash.new { |h, k| h[k] = [] }

    LENTILLES_RAILS.each do |key|
      ouvrir_lentille key
      infirmes[key] << "popup Mes tâches" if css_select("turbo-frame#my-tasks-popup").empty?
      infirmes[key] << "calque spotlight" if css_select("#tn-spotlight-flight").empty?
      infirmes[key] << "aide clavier (?)" if css_select("[data-testid=kbd-help]").empty?
      infirmes[key] << "barre latérale" if css_select("[data-testid=notifications-sidebar]").empty?
    end

    assert_empty infirmes,
      "barre sans ses dépendances : #{infirmes.map { |k, v| "#{k} → #{v.join(' / ')}" }.join(' ; ')}"
  end

  # Le piège déjà payé une fois : le `<footer>` porte un `backdrop-blur`, il
  # devient donc le BLOC CONTENEUR de tout descendant `fixed` — un `<dialog>`
  # ou un calque placé dedans se replierait DANS la barre. Ils sont dehors, et
  # ce test le tient pour les deux shells.
  test "la popup des tâches et le calque « mis en avant » vivent HORS du footer" do
    sign_in_partout

    [ "projecto", "planto" ].each do |key|
      ouvrir_lentille key
      assert_select "turbo-frame#my-tasks-popup", 1, "#{key} : la coquille de la popup"
      assert_select "#tn-spotlight-flight", 1, "#{key} : le port d'attache du calque"
      assert_select "footer.tn-my-bar turbo-frame#my-tasks-popup", 0,
        "#{key} : la popup est DANS le footer — son `backdrop-blur` deviendrait le bloc conteneur du <dialog>"
      assert_select "footer.tn-my-bar #tn-spotlight-flight", 0,
        "#{key} : le calque est DANS le footer — même piège, même repli"
    end
  end

  # ── ISC-1277 · une seule vérité ────────────────────────────────────────────

  test "la structure de la barre n'est écrite qu'à un seul endroit" do
    ecrivains = Dir.glob(Rails.root.join("app/views/**/*.erb")).select do |fichier|
      File.read(fichier).match?(/<footer[^>]*\btn-my-bar\b/)
    end

    assert_equal [ Rails.root.join("app/views/shared/_my_bar.html.erb").to_s ], ecrivains.sort,
      "la barre doit vivre dans UN partial : une seconde copie, ce sont deux vérités à " \
      "entretenir et la prochaine icône n'arrive que d'un côté"
  end

  # ── ISC-1282 · là où elle ne va PAS ────────────────────────────────────────

  test "les layouts hors application interne ne rendent pas la barre" do
    fautifs = LAYOUTS_SANS_BARRE.keys.select do |nom|
      Rails.root.join("app/views/layouts/#{nom}.html.erb").read.include?("shared/my_bar")
    end

    assert_empty fautifs,
      "la My Bar est le lanceur du travail personnel dans l'app interne ; elle n'a rien à faire " \
      "dans ces shells : #{fautifs.join(', ')}"
  end

  test "chaque layout exclu porte sa raison écrite" do
    # Sans ça, la liste ci-dessus devient du décor : on y ajoute un nom par
    # symétrie sans que personne ait à dire pourquoi.
    muets = LAYOUTS_SANS_BARRE.reject { |_nom, raison| raison.to_s.strip.length > 10 }
    assert_empty muets.keys, "une exclusion sans raison est un oubli déguisé : #{muets.keys.join(', ')}"
  end

  test "l'écran de connexion n'a pas de My Bar" do
    get new_session_path
    assert_response :success
    assert_select "footer.tn-my-bar", 0, "la barre n'a aucun sens déconnecté"
    assert_select "[data-testid=kbd-help]", 0
  end

  # ── ISC-1279 · le contenu ne passe plus sous la barre ──────────────────────

  test "le <main> des lentilles réserve la place du bas quand on est connecté" do
    sign_in_partout
    ouvrir_lentille "planto"

    classes = css_select("main").first["class"].to_s
    assert_includes classes, "pb-24",
      "sans réserve, le dernier élément de l'écran se lit DERRIÈRE la barre (`fixed`, donc hors du flux)"
  end

  test "déconnecté, le <main> ne garde pas une bande vide en bas" do
    get new_session_path
    assert_response :success
    classes = css_select("main").first["class"].to_s
    assert_not_includes classes, "pb-24",
      "pas de barre, donc pas de réserve : sinon une page courte finit sur une bande blanche"
  end

  # ── ISC-1285 · en français, et rien de neuf à traduire ─────────────────────

  test "les libellés de la barre sont les mêmes clés FR sur une lentille que sur Projecto" do
    sign_in_partout
    ouvrir_lentille "planto"

    assert_select "[data-testid=tray-toggle-tasks][aria-label=?]", I18n.t("my_bar.tasks")
    assert_select "[data-testid=tray-toggle-timesheets][aria-label=?]", I18n.t("my_bar.timesheets")
    assert_select "[data-testid=my-bar-pings][aria-label=?]", I18n.t("ui.pings_2")
    assert_select "[data-testid=my-bar-account][href=?]", account_path
  end

  # ── Les liens mènent aux bonnes pages DEPUIS une lentille ──────────────────
  #
  # Un chemin relatif qui supposerait Projecto donnerait ici `/planto/drafts`.
  test "les destinations de la barre sont absolues, pas relatives à la lentille" do
    sign_in_partout
    ouvrir_lentille "planto"

    assert_select "details a[href=?]", "/app/brouillons"
    assert_select "[data-testid=tray-toggle-tasks]" do |elements|
      # « Mes tâches » est un lien vers la popup, pas un `<details>` : son href
      # doit rester la route globale.
      assert_equal my_tasks_popup_path, elements.first["href"]
    end
  end
end

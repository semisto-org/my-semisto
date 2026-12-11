require "test_helper"

# Parité visuelle du SHELL — la barre permanente.
#
# Relevé au `getComputedStyle` sur le vrai Basecamp le 2026-08-02
# (Reference/Basecamp/VISUAL-SPEC.md §1) : leur `.perma-toolbar` vit DANS
# `main.main-content`, se tire hors du padding par `margin: -40px -40px 0`,
# fait **40 px** exactement, porte le MÊME fond que le panneau et un filet en
# `box-shadow: 0 1px 0` — pas une `border-bottom`, qui lui coûterait son
# pixel de hauteur.
#
# Chez nous elle flottait sur le fond de page, en 49 px et sur toute la largeur
# de la fenêtre : trois bandes empilées avant le contenu, dont deux de même
# hauteur. C'est le grief que Michael a nommé en premier, et il touchait TOUS
# les écrans — d'où une probe à l'échelle du shell et non un correctif d'écran.
class ShellVisualParityTest < ActionDispatch::IntegrationTest
  # Les outils dont l'écran est un `show` de recording racine. Ceux dont l'URL
  # EST la destination (`Tool::URL_KINDS` : lien externe, carte du Semisto
  # Designer) n'ont pas d'écran — ils sortent de l'app ; `reporting` a son
  # propre espace.
  # Le Calendrier n'a plus d'écran : il renvoie au calendrier du hub (2026-10-29).
  # Les check-ins (outil caché, 2026-12-04) n'ont plus d'écran v1 : leurs adresses
  # redirigent vers le projet en React. Le chat n'a plus d'écran d'outil (2026-12) :
  # `/campfires/:id` redirige vers la Messagerie.
  TOOLS_WITH_SCREEN = (Tool::KINDS - Tool::URL_KINDS - %w[reporting questionnaire campfire] - Tool::OFF_TAB_KINDS).freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
  end

  # --- La règle, sur un écran de référence -----------------------------------

  test "la barre appartient au panneau, pas au fond de page" do
    get tool_screen_path("todoset")

    barre = css_select("[data-panel] [data-testid=perma-toolbar]")
    assert_equal 1, barre.size,
      "hors du panneau, la barre est un second en-tête : deux bandes de même hauteur avant le contenu"
  end

  test "la barre se tire hors du padding du panneau" do
    get tool_screen_path("todoset")
    classes = toolbar_classes

    # `px-5 sm:px-11 pt-8` sur le panneau → les marges négatives qui l'annulent.
    # Sans elles, la barre est en retrait des bords et se lit comme une boîte
    # posée dans le contenu, au lieu de l'ourlet du panneau.
    assert_includes classes, "-mx-5"
    assert_includes classes, "sm:-mx-11"
    assert_includes classes, "-mt-8"
  end

  test "la barre fait 40 px, et son filet est une ombre" do
    get tool_screen_path("todoset")
    classes = toolbar_classes

    assert_includes classes, "h-10", "40 px mesurés chez eux — pas la hauteur de l'en-tête"
    assert_includes classes, "shadow-hairline"
    assert_not_includes classes, "border-b",
      "une border-bottom ajoute son pixel à la boîte : la barre ne ferait plus 40 px"
  end

  test "la barre ne se détache pas du panneau par la couleur" do
    get tool_screen_path("todoset")
    classes = toolbar_classes

    assert_includes classes, "bg-white", "même fond que le panneau, comme chez eux"
    assert_not_includes classes, "backdrop-blur",
      "un fond translucide laisse transparaître le contenu qui défile dessous"
  end

  test "elle colle sous l'en-tête, et le contenu défile dessous" do
    get tool_screen_path("todoset")
    classes = toolbar_classes

    assert_includes classes, "sticky"
    assert_includes classes, "top-12", "l'en-tête du shell fait 48 px : la barre s'y accroche juste dessous"
  end

  # --- La complétude : aucun écran d'outil ne l'oublie -----------------------

  test "chaque outil porte sa barre, dans son panneau" do
    manquants = TOOLS_WITH_SCREEN.reject do |kind|
      get tool_screen_path(kind)
      response.successful? && css_select("[data-panel] [data-testid=perma-toolbar]").size == 1
    end

    assert_empty manquants,
      "Écrans d'outil sans barre permanente dans le panneau : #{manquants.join(', ')}. " \
      "Remède : `perma_toolbar crumbs: recording_crumbs(@recording), …` en tête de la vue."
  end

  # Une page « pleine toile » (`no_panel`) n'a pas de panneau où accrocher la
  # barre : elle disparaîtrait sans bruit. Le jour où l'une d'elles en déclare
  # une, ce test le dit — au lieu de la laisser s'évaporer.
  test "aucune page pleine toile ne déclare de barre" do
    sans_panneau = Dir[Rails.root.join("app/views/**/*.html.erb")].select do |f|
      source = File.read(f)
      source.include?("content_for :no_panel") && source.match?(/^\s*<%\s*perma_toolbar/)
    end

    assert_empty sans_panneau.map { |f| f.sub("#{Rails.root}/", "") },
      "ces pages n'ont pas de panneau : leur barre ne serait rendue nulle part"
  end

  # --- Une seule échelle de titre d'écran ------------------------------------

  # Mesuré chez eux : **24 px / poids 800 / `letter-spacing -0,57px`** à
  # surface étroite (616) — et la MÊME sur tous leurs écrans, outil comme
  # accueil de projet. Nous en avions quatre (24/700, 24/800, 30/600, 36/600) :
  # quatre réponses à la même question, donc aucune hiérarchie lisible.
  #
  # P-j (§13 ter) — le relevé de 616 n'avait vu que la SORTIE ÉTROITE : à
  # 1328, leur `perma-header__title` fait **36/800** sur l'écran d'outil COMME
  # sur l'accueil projet. Leur titre est UNE échelle FLUIDE (24 → 36), pas un
  # cran unique — le même piège que 284 et 190. La règle S-b gagne un axe :
  # `text-2xl lg:text-4xl`, toujours à UN seul endroit (`screen_title_class`).
  #
  # Le CHAT est la seule exception relevée : son écran n'a aucun H1, parce que
  # le salon prend toute la hauteur et qu'un titre la lui mangerait.
  test "tous les écrans d'outil partagent une seule échelle de titre" do
    hors_regle = TOOLS_WITH_SCREEN.filter_map do |kind|
      get tool_screen_path(kind)
      titre = css_select("h1").first
      next if titre.nil? # le chat n'en a pas, et c'est mesuré
      classes = titre["class"].to_s
      [ kind, classes[0, 60] ] unless classes.include?("text-2xl") && classes.include?("lg:text-4xl") && classes.include?("font-extrabold")
    end

    assert_empty hors_regle,
      "Écrans qui inventent leur propre échelle de titre : #{hors_regle.map(&:first).join(', ')}. " \
      "Remède : `<h1 class=\"<%= screen_title_class %>\">` — la règle vit dans ApplicationHelper."
  end

  # --- La complétude : aucune LENTILLE ne l'oublie non plus -------------------

  # #577 — remplace le garde-fou temporaire qui vivait ici (« aucune vue de
  # lentille ne déclare une barre que son layout n'accroche pas »). Il ne
  # prouvait qu'une chose : que personne ne s'était encore brûlé. Le layout
  # `interface` porte désormais son panneau et son `yield :perma_toolbar`, donc
  # on peut EXIGER la barre au lieu d'interdire de la déclarer.
  #
  # Les chemins ne sont pas écrits à la main : `Interface.path` est celui que
  # l'app utilise pour son switcher. Un lens ajouté à `Interface::SHELLS` entre
  # donc dans la probe sans qu'on y pense — c'est ce qui la rend complète.
  test "chaque lentille porte sa barre, dans son panneau" do
    ouvrir_toutes_les_lentilles

    manquantes = (LENTILLES - COQUILLES_PROPRES).reject do |key|
      atteindre ecran_v1(key)
      response.successful? && css_select("[data-panel] [data-testid=perma-toolbar]").size == 1
    end

    assert_empty manquantes,
      "Lentilles dont l'écran racine n'a pas de barre permanente dans le panneau : " \
      "#{manquantes.join(', ')}. Remède : `shared/_interface_header` la déclare pour " \
      "toute lentille (garde `Current.interface`) ; un écran à l'en-tête sur mesure " \
      "(Réseau) la déclare lui-même avec `perma_toolbar crumbs: […]`."
  end

  test "Administratif porte sa propre barre, qui dit où l'on est" do
    ouvrir_toutes_les_lentilles
    COQUILLES_PROPRES.each do |key|
      # La racine d'Administratif mène à l'accueil React (v2) ; la barre se lit
      # sur un écran v1 encore servi.
      atteindre key == "administratio" ? "/administratio/deadlines?ancienne=1" : Interface.path(key)
      assert response.successful?, key
      assert_select "[data-testid=administratio-barre] [aria-current=page]", minimum: 1
      assert_select "[data-testid=perma-toolbar]", 0
    end
  end

  test "une lentille entièrement en v2 mène à son app React, et à rien d'autre" do
    ouvrir_toutes_les_lentilles
    assert_not_empty Interface::SPA_SHELLS
    Interface::SPA_SHELLS.each do |key|
      assert_includes Interface::SHELLS, key, "#{key} n'est pas une lentille du registre"
      get Interface.path(key)
      assert_response :moved_permanently, key
      assert_match %r{\Ahttp://[^/]+/app/}, response.location, "#{key} : la racine doit mener à la v2"
    end
  end

  # Le fil doit dire le nom de la lentille — c'est le minimum exigé par #577.
  # Une barre vide passerait la probe ci-dessus tout en n'apprenant rien.
  test "le fil de chaque lentille nomme la lentille" do
    ouvrir_toutes_les_lentilles

    muettes = (LENTILLES - COQUILLES_PROPRES).reject do |key|
      atteindre ecran_v1(key)
      css_select("[data-testid=perma-crumbs]").text.include?(I18n.t("interface.#{key}"))
    end

    assert_empty muettes,
      "Lentilles dont le fil ne porte pas leur nom : #{muettes.join(', ')}. " \
      "La barre sert à dire d'où l'on vient ; sans le nom de la lentille elle ne dit rien."
  end

  test "Contacto : l'édition d'une fiche, son seul écran v1, porte son retour et non la barre permanente" do
    InterfaceGrant.find_or_create_by!(user: @user, interface: "contacto", hub: @hub)
    contact = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "Sonde")
    atteindre edit_contacto_contact_path(contact, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=perma-toolbar]", 0
    assert_select "a[href=?]", contacto_contact_path(contact), text: /Léa/
    assert_select "footer.tn-my-bar", 1
  end

  private

  # Les sept lentilles de la constellation. Projecto est exclu : il vit à la
  # racine, sous le layout `application`, et il est déjà couvert plus haut par
  # la probe des écrans d'outil.
  # Une lentille entièrement en v2 (`Interface::SPA_SHELLS`) n'a plus d'écran
  # Rails où lire sa barre : elle sort des probes, et le test « sa racine mène
  # à la v2 » la garde.
  # Contacto sort de ces deux probes : toutes ses pages de lecture (liste, fiche,
  # doublons) mènent à React, et le seul écran v1 qu'il sert encore (l'édition
  # d'une fiche) n'a PAS de barre permanente, par construction (il porte son lien
  # de retour). Ce n'est pas un oubli : le test « Contacto : l'édition d'une fiche »
  # ci-dessous le tient, et la My Bar comme le cadre de cette page sont mesurés par
  # `my_bar_layouts_test` et `cadre_test`.
  LENTILLES = (Interface::SHELLS - %w[projecto contacto] - Interface::SPA_SHELLS).freeze
  # Administratif façon Stripe (2026-10-20) — Administratif a sa propre coquille :
  # sa barre latérale dit où l'on est, il n'a ni panneau ni barre permanente.
  COQUILLES_PROPRES = %w[administratio].freeze

  # Chaque lentille a sa propre porte : grant hub-scopé pour les cinq du
  # registre, lecture ouverte pour Planto, superadmin pour Réseau. Sans ça la
  # probe mesurerait des redirections vers la racine, pas des écrans.
  def ouvrir_toutes_les_lentilles
    # Une liste vide ferait passer les deux probes sans rien mesurer.
    assert_not_empty LENTILLES, "aucune lentille trouvée : les probes ne prouveraient rien"
    Interface::GRANT_SHELLS.each do |key|
      InterfaceGrant.find_or_create_by!(user: @user, interface: key, hub: @hub)
    end
    @user.update!(superadmin: true)
  end

  # La racine d'une lentille REDIRIGE vers son écran le plus utile (Academio →
  # ses activités, Administratio → sa vue d'ensemble…). C'est cet écran-là que
  # la probe doit mesurer. Le compteur borne la chaîne : un refus d'accès
  # renvoie vers `/`, et sans borne une boucle de redirection pendrait le test
  # au lieu de le faire rougir.
  # Une lentille dont la racine mène à l'app React (v2) se mesure sur un écran
  # v1 encore servi : la liste des Contacts est en React, la fiche reste en v1.
  # Réseau : la table des hubs et la liste des savoirs de Nova sont en React
  # (/network → /app/network/hubs) ; l'édition d'un savoir global reste un écran v1.
  # Academio : toutes ses pages de lecture mènent à React ; l'écran v1 encore
  # servi est celui des Documents (le coffre du pôle, lu en `?ancienne=1`).
  def ecran_v1(key)
    return edit_network_nova_skill_path(NovaSkill.create!(hub: nil, title: "Savoir de sonde", body: "<p>Un savoir.</p>"), ancienne: 1) if key == "network"
    return academio_documents_path(ancienne: 1) if key == "academio"

    Interface.path(key)
  end

  def atteindre(path)
    get path
    3.times { break unless response.redirect?; follow_redirect! }
  end

  def toolbar_classes
    css_select("[data-testid=perma-toolbar]").first["class"].to_s
  end

  # Installe l'outil et rend le chemin de son écran. Les routes suivent toutes
  # `<kind>_path(recording_racine)` — sauf l'outil `plan`, dont la scène est un
  # Concept depuis D15 (route `concepts#show`).
  def lien_outil(kind) = kind == "designer_map" ? "#{SemistoDesigner.base_url}/maps/1" : "https://example.org"

  def tool_screen_path(kind)
    tool = @projet.tools.find_by(kind: kind) ||
           @projet.install_tool!(kind: kind, creator: @user, url: (lien_outil(kind) if Tool::URL_KINDS.include?(kind)))
    # La racine de l'outil « Rétrospective » est la liste des rétros (2026-10-27).
    route_kind = { "plan" => "concept", "retrospective" => "retrospective_board" }.fetch(kind, kind)
    # `?ancienne=1` : la racine d'un outil est la page v1 que mesure cette sonde (l'outil a son écran React).
    send("#{route_kind}_path", tool.root_recording, ancienne: 1)
  end
end

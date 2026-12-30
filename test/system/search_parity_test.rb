require "application_system_test_case"

# Vérification de PARITÉ — Recherche globale (issue #11, ISC-173→182) — écran
# Basecamp 5 article 1097 (« Searching »).
#
# Ce test n'implémente RIEN de neuf : il PROUVE l'état réel de la Recherche
# (base livrée + mergée) en exerçant chaque affordance vérifiable au navigateur
# (desktop + mobile) et en capturant un screenshot par état. La checklist
# PASS/PARTIEL/GAP/indirect par ISC vit dans le corps de la PR.
#
# Parité = fonction & structure, JAMAIS la langue : les libellés Basecamp
# (« Search for this », « Best match / Most recent ») sont rendus en FR d'après
# le design (« Rechercher », « Pertinence / Récents »). Un GAP de libellé n'est
# signalé que si c'est de l'anglais Basecamp verbatim, une clé i18n manquante
# (« Translation missing »), ou une affordance absente.
#
# Ce qui n'est PAS pilotable en UI (raccourcis clavier ⌘J / ⌘Enter / ⇧Enter câblés
# côté JS, facettes « Anyone » / « All projects » / « Hide Chats » / « Clear » /
# « Include archived » non exposées à l'écran, extrait surligné, avatars/date/icône
# par résultat) est prouvé indirectement (contrat serveur / modèle / wiring
# Stimulus) et signalé PARTIEL/GAP dans la PR — jamais faussement coché.
class SearchParityTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)   # admin de deux hubs (wallonie + catalunya)
    @other = users(:two)

    # Le hub que le contrôleur choisit par défaut (première membership) — robuste,
    # cf. docs_files_parity_test / project_schedule_parity_test.
    @hub       = @user.memberships.order(:created_at, :id).first.hub
    @other_hub = @user.memberships.order(:created_at, :id).map(&:hub).find { |h| h != @hub }

    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # ---- helpers -------------------------------------------------------------

  # Un recordable Document (facette « files »), avec titre + corps ActionText —
  # le scope Recording.search matche l'un OU l'autre (ISC-176/182).
  def seed_doc(title, body: "Contenu générique", project: @project, parent: @vault,
               creator: @user, status: "active")
    doc = Recording.compose!(bucket: project, creator: creator, parent: parent,
                             recordable: Document.new, title: title)
    doc.recordable.update!(body: "<div>#{body}</div>")
    doc.update!(status: status) unless status == "active"
    doc
  end

  def search!(**params)
    visit search_path(ancienne: 1, **params)
  end

  # ---- ISC-173 : ouverture (menu Basecamp + ⌘/Ctrl+J) -----------------------

  test "the jump menu opens app-wide via the wordmark and the global Cmd/Ctrl+J shortcut (ISC-173)" do
    sign_in_as @user
    visit root_path(ancienne: 1)

    # Le menu Jump est monté dans le layout, app-wide.
    assert_selector "[data-controller~='jump-menu']", wait: ATTENTE_SERVEUR
    # L'hôte des raccourcis globaux (⌘/Ctrl+J → jump-menu:open) est sur <body>.
    assert_selector "body[data-controller~='keyboard']"
    # Le champ de recherche vit dans le panneau (caché tant que fermé).
    assert_selector "input[name='q']", visible: :all

    # Panneau fermé au départ…
    assert_selector "[data-jump-menu-target='panel'][hidden]", visible: :all
    # …⌘/Ctrl+J émet `jump-menu:open` (keyboard_controller) → le panneau s'ouvre.
    page.execute_script("document.dispatchEvent(new CustomEvent('jump-menu:open'))")
    assert_selector "[data-jump-menu-target='panel']:not([hidden])", wait: ATTENTE_SERVEUR
    screenshot_responsive "search-01-jump-open"
  end

  # ---- ISC-174 : Jump-to (navigateur rapide) + tuiles + « Search for this » --

  test "the jump-to panel matches projects/recents and offers Search-for-this, with FR labels, without quick tiles (ISC-174/181)" do
    sign_in_as @user
    seed_doc "Pommier — plan de taille", body: "greffe en fente"

    # Panneau live rendu côté serveur (mode=jump, layout:false), tel que le
    # récupère jump_to_controller à la frappe.
    search!(mode: "jump", q: "pommier")
    assert_selector "[data-testid='jump-to-panel']", wait: ATTENTE_SERVEUR

    # 2026-10-28 (Michael) — plus de tuiles d'accès rapide : le panneau ne
    # sert qu'à chercher (Rapports et La totale vivent dans le menu du compte).
    within("[data-testid='jump-to-panel']") do
      assert_no_link I18n.t("nav.activity")
      assert_no_link I18n.t("nav.calendar")
      assert_no_link I18n.t("nav.reports")
      assert_no_link I18n.t("nav.everything") # « La totale »
    end

    # Section « Récents » alimentée par le spine (Recording.search) + libellé FR.
    assert_text I18n.t("search.jump.recents") # « Récents » — PROUVE le fix i18n
    assert_text "Pommier — plan de taille"

    # Lien « Search for this » (élargit la frappe) rendu en FR d'après le design.
    assert_selector "[data-testid='search-for-this']"
    assert_text I18n.t("search.search_for_this", q: "pommier")

    # Aucune clé i18n manquante dans le panneau (régression : search.jump.* et
    # search.search_for_this étaient absents → « translation missing »).
    refute_match(/translation missing/i, page.text)
    screenshot_responsive "search-02-jump-to"
  end

  # ---- ISC-176 / 182 : résultats cross-projet sur l'index unique (spine) -----

  test "results list cross-project recordings from the single spine index with title/tool/context (ISC-176/182)" do
    sign_in_as @user
    a = seed_doc "Pommier fruitier", body: "verger"
    b = seed_doc "Note de verger", body: "un pommier greffé"

    search!(q: "pommier")
    assert_selector "h1", text: I18n.t("ui.recherche_titre"), wait: ATTENTE_SERVEUR

    # Les deux recordings matchent (titre OU corps) — index unique, tous
    # recordables confondus (ISC-182).
    assert_text "Pommier fruitier"       # match titre
    assert_text "Note de verger"         # match corps

    # Chaque résultat porte AU MOINS : titre lié + contexte projet.
    assert_text @project.name            # « Jardin Dupont » (contexte projet)

    # Le GAP ISC-176 d'alors est COMBLÉ (#199) : extrait avec terme surligné —
    # le test s'inverse et prouve l'enrichissement (#696).
    assert_selector "mark", text: /pommier/i
    screenshot_responsive "search-03-results"
  end

  # ---- ISC-177 : tri « Pertinence » / « Récents » ---------------------------

  test "the Best-match / Most-recent toggle actually reorders results (ISC-177)" do
    sign_in_as @user
    older = seed_doc "Pommier en titre", body: "rien"   # match titre (rank 0)
    sleep 0.01
    newer = seed_doc "Autre note",       body: "un pommier caché" # match corps (rank 1), plus récent

    # Les deux liens de tri sont présents (libellés FR).
    search!(q: "pommier")
    assert_link I18n.t("ui.search_best_match")  # « Pertinence »
    assert_link I18n.t("ui.search_most_recent") # « Récents »

    # Pertinence : le match de TITRE passe avant le match de CORPS.
    search!(q: "pommier", sort: "best_match")
    assert page.text.index("Pommier en titre") < page.text.index("Autre note"),
           "best_match : titre avant corps"

    # Récents : ordre par date décroissante → le plus récent d'abord.
    search!(q: "pommier", sort: "most_recent")
    assert page.text.index("Autre note") < page.text.index("Pommier en titre"),
           "most_recent : le plus récent d'abord"
    screenshot_responsive "search-04-sort"
  end

  # ---- ISC-178 : facettes — présentes vs. absentes (GAP) ---------------------

  test "the facet bar exposes All-tools and the 12-months/all-time range, but NOT person/chips/hide-chats/clear (ISC-178 PARTIAL)" do
    sign_in_as @user
    seed_doc "Pommier facette"

    search!(q: "pommier")

    # PRÉSENTS : « Tous les outils » + puces par outil ; plage 12 mois / Tout.
    assert_selector "[data-testid='search-facets']", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid='facet-tool-all']"
    assert_selector "[data-testid='facet-tool']", minimum: 3
    assert_link I18n.t("ui.search_12_months") # « 12 mois »
    assert_link I18n.t("ui.search_all_time")  # « Tout »

    # ABSENTS à l'écran (GAP structurel vs article 1097) — bien que le backend
    # gère les params : person_id / project_ids(chips) / hide_chats / archived,
    # et qu'un lien « Clear/Effacer » soit attendu.
    assert_no_selector "select[name='person_id'], [data-testid='facet-person']"     # « Anyone »
    assert_no_selector "[data-testid='facet-projects'], [data-testid='project-chip']" # « All projects » → chips
    assert_no_selector "input[name='hide_chats'], [data-testid='facet-hide-chats']"  # « Hide Chats & Pings »
    assert_no_selector "[data-testid='facet-clear']"                                  # « Clear »
    screenshot_responsive "search-05-facets"
  end

  # ---- ISC-175 : raccourcis ⌘Enter / ⇧Enter (JS) + toggle « archivés » -------

  test "panel shortcuts (all-projects / current-project) are wired, and archived scope works at the backend though no UI toggle (ISC-175/179)" do
    sign_in_as @user

    # Le contrôleur qui porte ⌘/Ctrl+Enter (tous projets) et ⇧Enter (projet
    # courant) est monté sur le champ du jump menu (ISC-175).
    visit root_path(ancienne: 1)
    assert_selector "[data-controller~='jump-to'][data-jump-to-url-value]", visible: :all

    # Le backend gère « Include archived projects » (ISC-179) : un recording
    # archivé n'apparaît QUE si archived=1.
    seed_doc "Pommier archivé", status: "archived"

    search!(q: "pommier")                 # défaut : actifs seulement
    assert_no_text "Pommier archivé"

    search!(q: "pommier", archived: "1")  # inclure les archivés
    assert_text "Pommier archivé"

    # GAP structurel : aucun toggle « Include archived / projets archivés » ni
    # « en bas du panneau » n'est rendu à l'écran (param piloté à la main).
    assert_no_selector "input[name='archived'], [data-testid='facet-archived']"
    refute_match(/projects archiv/i, page.text)
    screenshot_responsive "search-06-archived"
  end

  # ---- ISC-179 : portée = ce que l'utilisateur peut voir --------------------

  test "results are limited to projects the user can see (ISC-179)" do
    # @other est membre SIMPLE (non-admin) de son hub — la portée est filtrée en SQL.
    hub2 = @other.memberships.order(:created_at, :id).first.hub

    # Projet all_access → visible sans appartenance.
    shared = Project.create!(hub: hub2, name: "Verger commun", kind: "design",
                             creator: @user, access: "all_access")
    sv = shared.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    seed_doc "Pommier partagé", project: shared, parent: sv, creator: @user

    # Projet invite_only sans @other membre → hors de sa portée.
    hidden = Project.create!(hub: hub2, name: "Projet privé", kind: "design",
                             creator: @user, access: "invite_only")
    hv = hidden.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    seed_doc "Pommier confidentiel", project: hidden, parent: hv, creator: @user

    sign_in_as @other
    search!(q: "pommier")
    assert_text "Pommier partagé"
    assert_no_text "Pommier confidentiel" # hors de sa portée
    screenshot_responsive "search-07-scope"
  end

  # ---- ISC-180 (Anti) : isolation inter-hubs de la recherche ----------------

  test "search never returns results from another hub (ISC-180)" do
    sign_in_as @user

    # Donnée dans le hub courant.
    seed_doc "Pommier wallon"

    # Donnée homonyme dans l'AUTRE hub (l'utilisateur y est pourtant admin).
    other_project = Project.create!(hub: @other_hub, name: "Hort catalan", kind: "design", creator: @user)
    ov = other_project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    seed_doc "Pommier catalan", project: other_project, parent: ov, creator: @user

    search!(q: "pommier")
    assert_text "Pommier wallon"
    assert_no_text "Pommier catalan" # aucune fuite inter-hubs (ISC-4/40/180)
    screenshot_responsive "search-08-hub-isolation"
  end

  # ---- ISC-178/182 : la facette « outils » filtre sur l'index unique ---------

  test "the All-tools facet narrows the single index by recordable type, not a per-tool search (ISC-178/182)" do
    sign_in_as @user
    seed_doc "Pommier document" # recordable Document → facette « files »

    # Sans filtre : présent.
    search!(q: "pommier")
    assert_text "Pommier document"

    # Facette « files » (Document ∈ files) : toujours présent.
    search!(q: "pommier", tool: "files")
    assert_text "Pommier document"

    # Facette « messages » (Message only) : le Document est exclu — même index,
    # simple restriction par recordable_type (facette transverse, ISC-182).
    search!(q: "pommier", tool: "messages")
    assert_no_text "Pommier document"
    screenshot_responsive "search-09-tool-facet"
  end

  # ---- États vides ----------------------------------------------------------

  test "blank query prompts for a term; a no-match query yields empty sections (ISC-176)" do
    sign_in_as @user
    seed_doc "Pommier présent"

    # Requête vide → invite à taper un terme.
    search!
    assert_text I18n.t("ui.tape_un_terme_dans_la_barre_de_recherche")

    # Requête sans correspondance → sections rendues, comptes à zéro.
    search!(q: "zzzznomatchxyz")
    assert_selector "h2", text: /#{Regexp.escape(I18n.t('ui.lbl_contenus'))} \(0\)/i
    assert_no_text "Pommier présent"
    screenshot_responsive "search-10-empty"
  end

  # ---- ISC-182 : pas de menu ••• (overflow) sur l'écran de recherche ---------

  test "the search screen has no ••• overflow menu (structural GAP, app-wide fidelity)" do
    sign_in_as @user
    seed_doc "Pommier overflow"
    search!(q: "pommier")

    # Décision Michael : l'absence d'un ••• attendu = GAP structurel signalé.
    assert_no_selector "[data-testid$='overflow']"
    assert_no_text "•••"
    screenshot_responsive "search-11-no-overflow"
  end
end

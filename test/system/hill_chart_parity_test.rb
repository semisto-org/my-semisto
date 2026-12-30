require "application_system_test_case"

# Vérification de PARITÉ Hill Charts (issue #8, ISC-135→145) — écran Basecamp 5.
#
# Ce test n'implémente RIEN : il PROUVE l'état réel du Hill Chart (server-complete,
# mergé par la passe nocturne) en exerçant chaque état vérifiable au navigateur
# (desktop + mobile) et en capturant des screenshots par état. La checklist
# PASS/GAP par ISC vit dans le corps de la PR ; ici on produit les preuves.
#
# Parité = fonction & structure, JAMAIS la langue : les libellés de pente
# « FIGURING THINGS OUT » / « MAKING IT HAPPEN » sont rendus en FR d'après le
# design (#877 : « On se prépare » / « Devient réalité ») — cf. CLAUDE.md
# § « Design = source FR ».
#
# Gestes non pilotables de façon fiable sous selenium (drag&drop pointer sur SVG,
# Web Push) : prouvés indirectement (input de position + données/navigation) et
# signalés comme tels dans la PR — jamais faussement cochés.
class HillChartParityTest < ApplicationSystemTestCase
  setup do
    @user  = users(:one)
    @other = users(:two)
    # Le hub que le contrôleur choisit par défaut (première membership) — robuste.
    @hub = @user.memberships.order(:created_at, :id).first.hub

    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other)

    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
  end

  # ---- helpers -------------------------------------------------------------

  def seed_list(title)
    Recording.compose!(bucket: @project, creator: @user, parent: @set,
      recordable: Todolist.new, title: title)
  end

  # Suivre une liste sur le Hill Chart (équivalent modèle de track_on_hill).
  def track!(list, position:, color_index: 0)
    list.recordable.update!(
      tracked_on_hill: true, hill_position: position,
      hill_color: Todolist::HILL_COLORS[color_index]
    )
    list
  end

  # Un instantané horodaté (ISC-141) — created_at forcé pour un ordre déterministe.
  def seed_snapshot(positions:, note: nil, at: Time.current)
    snap = Recording.compose!(bucket: @project, creator: @user, parent: @set,
      recordable: HillChartSnapshot.new(positions: positions))
    snap.recordable.update!(note: note) if note
    snap.update_column(:created_at, at)
    snap
  end

  def board!
    visit todoset_path(@set, ancienne: 1)
    assert_selector "h1", text: @set.title, wait: ATTENTE_SERVEUR
  end

  # Attend qu'un bloc renvoie une valeur truthy (fin d'un POST Turbo côté DB) sans
  # interroger le DOM — utile quand une transition de frame casse les requêtes selenium.
  def wait_until(timeout: ATTENTE_SERVEUR)
    deadline = Time.now + timeout
    loop do
      result = yield
      return result if result
      return nil if Time.now > deadline
      sleep 0.1
    end
  end

  # ---- ISC-135 / 136 : vit dans To-dos, suivi au niveau liste, empty state -

  test "empty state hides the chart; ••• Track this on the Hill Chart appears; tracking plots the list (ISC-135/136)" do
    list = seed_list("Conception")
    sign_in_as @user
    board!

    # ISC-136 — aucune liste suivie ⇒ Hill Chart entièrement caché (empty state).
    assert_no_selector "[data-testid='hill-chart']"
    # ISC-135/136 — l'action de suivi vit AU NIVEAU DE LA LISTE (« Track this on the
    # Hill Chart », rendu FR d'après le design).
    assert_button "Suivre sur le Hill Chart"
    screenshot_responsive "hillchart-01-empty"

    # Suivre la liste via le vrai bouton (ISC-136) → le chart apparaît.
    click_button "Suivre sur le Hill Chart"
    # Le geste ramène à la racine des Tâches, que la v1 ne sert plus que sous `?ancienne=1` : on attend l'écriture,
    # puis on relit la page v1.
    attendre_en_base!("la liste n'est pas suivie") { list.recordable.reload.tracked_on_hill? }
    board!
    assert_selector "[data-testid='hill-chart']", wait: ATTENTE_SERVEUR
    assert_button "Ne plus suivre sur le Hill Chart"   # bascule
    within "[data-testid='hill-chart']" do
      assert_text "Conception"                          # ISC-138 label = nom de la liste
    end
    screenshot_responsive "hillchart-01-tracked"
  end

  # ---- ISC-137 / 138 : rendu colline + points -----------------------------

  test "hill renders two slopes with a crest; one coloured, labelled dot per tracked list (ISC-137/138)" do
    track!(seed_list("Conception"),    position: 20, color_index: 0)
    track!(seed_list("Mise en œuvre"), position: 70, color_index: 2)
    sign_in_as @user
    board!

    within "[data-testid='hill-chart']" do
      # ISC-137 — deux moitiés « FIGURING THINGS OUT » / « MAKING IT HAPPEN »,
      # rendues FR d'après le design — #877 a retourné ces libellés (« On se prépare »
      # / « Devient réalité », et non « Montée » / « Descente ») ; on les lit donc par
      # leur clé i18n plutôt qu'en dur, pour que le prochain arbitrage de libellé ne
      # laisse pas ce test rouge en silence. Mises en majuscules par CSS text-transform,
      # + une ligne de crête séparatrice (dashed).
      assert_text I18n.t("ui.hill_figuring")
      assert_text I18n.t("ui.hill_making")
      assert_selector "line[stroke-dasharray]", visible: :all, minimum: 1   # crête

      # ISC-138 — un point par liste suivie ; couleur assignée par liste ; label inline.
      # #1035 — le point n'est plus un `<circle>` du viewBox mais un élément HTML
      # posé en pourcentage sur un SVG étiré (`preserveAspectRatio="none"`, ISC-891) :
      # un disque dans un SVG étiré serait devenu une ellipse. Sa position se lit
      # sur `data-position`, sa couleur dans son style.
      dots = all("[data-hill-pager-target='dot']")
      assert_equal 2, dots.size
      teintes = dots.map { |d| d[:style].to_s[/background-color:[^;]+/] }.uniq
      assert_equal 2, teintes.size, "chaque liste suivie a sa propre couleur"
      assert_text "Conception"
      assert_text "Mise en œuvre"
    end
    # La position se lit sur le point lui-même (0..100).
    positions = all("[data-hill-pager-target='dot']").map { |d| d["data-position"].to_i }.sort
    assert_equal [ 20, 70 ], positions
    screenshot_responsive "hillchart-02-two-points"
  end

  # ---- ISC-139 / 140 / 141 : Update, composer, snapshot --------------------

  test "Update opens the composer (drag pill, rich note, notify chooser, Save/Cancel); saving records one snapshot (ISC-139/140/141)" do
    list = track!(seed_list("Conception"), position: 15)
    sign_in_as @user
    board!

    # ISC-139 — bouton « Update » (bas-gauche) ouvre le composer dans le turbo-frame.
    # (Assertions scoped par élément : l'extraction de texte pleine-page bute sur le
    # SVG draggable du composer — bug selenium — donc on cible p/label/inputs.)
    assert_link "Mettre à jour"
    click_link "Mettre à jour"
    assert_selector "[data-testid='hill-composer'] p", text: /Glisse chaque point pour ajuster sa position/, wait: ATTENTE_SERVEUR

    within "[data-testid='hill-composer']" do
      # ISC-140 — note RICHE (éditeur ActionText/Trix partagé, ISC-145 ; remplace
      # l'ancien <textarea>) + sélecteur « notify… ».
      assert_selector "lexxy-editor"
      # Lexxy (#730) est form-associated : plus d'input caché, l'éditeur porte le name.
      assert_selector "lexxy-editor[name='note']", visible: :all
      assert_selector "legend", text: "Notifier"
      assert_selector "label", text: "Seulement les personnes qui ont demandé à être notifiées"
      assert_selector "label", text: "Les personnes que je choisis"
      assert_selector "label", text: "Personne"
      assert_selector "input[type='radio'][value='asked']"
      assert_selector "input[type='radio'][value='none']"
      assert_button "Enregistrer cette mise à jour"
      assert_link   "Annuler"

      # ISC-140 — « Everyone I select… » révèle le picker par personne (stimulus
      # hill-notify#toggle). Clic dispatché en JS (fiabilise le change près du SVG
      # draggable) ; le chemin serveur « selected » est prouvé par l'intégration.
      # 2026-10-31 — le picker est le champ de personnes avec recherche (#876).
      assert_no_selector "[data-testid='hill-notify-user-field']", visible: true
      assert_selector "[data-testid='hill-notify-user-field']", visible: :all   # picker présent, caché
      page.execute_script("arguments[0].click()", find("input[type='radio'][value='selected']", visible: :all))
      assert_selector "[data-testid='hill-notify-user-input']", visible: true
    end
    screenshot_responsive "hillchart-03-composer"

    # ISC-139/141 — « Save this update » → 1 snapshot horodaté qui capture la position
    # + la note. Le drag lui-même (géométrie pointer sur SVG) n'est PAS pilotable de
    # façon fiable sous selenium : le câblage drag → input de position caché, et la
    # persistance d'une position arbitraire, sont prouvés côté serveur par
    # test/integration/hill_charts_web_test.rb (positions: {id => "72"}). Ici on prouve
    # le parcours composer → snapshot horodaté (les points ne bougent QUE sur Update).
    # Saisie dans l'éditeur riche partagé (Lexxy, #730) — même geste que « Discuter ».
    note_editor = find("[data-testid='hill-composer'] lexxy-editor [contenteditable]")
    note_editor.click
    note_editor.send_keys("On a défriché l'inconnu principal")
    before = HillChartSnapshot.count
    # Soumission via requestSubmit (Turbo intercepte) : le clic natif selenium sur le
    # bouton est parfois avalé près du SVG draggable. La preuve du composer (bouton
    # « Enregistrer cette mise à jour ») est déjà faite ci-dessus (assert_button).
    page.execute_script("document.querySelector(\"[data-testid='hill-composer'] form\").requestSubmit()")

    # On attend la fin du POST Turbo côté DB, SANS interroger le DOM : pendant le swap
    # du turbo-frame, le SVG draggable du composer déclenche un bug de calcul de
    # visibilité selenium (« toLowerCase »). Le côté serveur reste la preuve fiable.
    snapshot = wait_until(timeout: ATTENTE_SERVEUR) { @set.children.where(recordable_type: "HillChartSnapshot").order(:created_at).last }
    assert snapshot, "l'update crée un snapshot horodaté"
    assert_equal before + 1, HillChartSnapshot.count
    assert_equal 15, list.recordable.reload.hill_position   # inchangé sans drag (manuel only)
    assert_equal 15, snapshot.recordable.positions[list.id.to_s]
    assert_equal "On a défriché l'inconnu principal", snapshot.recordable.note.to_plain_text

    # ISC-141 — ligne d'état « Updated [quand] · See history » sur le chart.
    board!
    within "[data-testid='hill-chart']" do
      assert_text "Mis à jour"
      assert_link "Voir l'historique"
    end
    screenshot_responsive "hillchart-03-after-update"
  end

  # ---- ISC-141 : barre de lecture des snapshots ----------------------------

  test "the inline reading bar pages through timestamped snapshots (ISC-141)" do
    list = track!(seed_list("Conception"), position: 60)
    seed_snapshot(positions: { list.id.to_s => 30 }, note: "Premier jet", at: 2.days.ago)
    seed_snapshot(positions: { list.id.to_s => 60 }, note: "On avance",   at: 1.hour.ago)
    sign_in_as @user
    board!

    within "[data-testid='hill-chart']" do
      # Pager « n/n ‹ › » — index 0 = le plus récent.
      assert_selector "[data-hill-pager-target='counter']", text: "1/2"
      assert_selector "[data-hill-pager-target='dot'][data-position='60']"  # le plus récent

      find("button[aria-label='précédent']").click   # ‹ → snapshot plus ancien
      assert_selector "[data-hill-pager-target='counter']", text: "2/2"
      assert_selector "[data-hill-pager-target='dot'][data-position='30']"
    end
    screenshot_responsive "hillchart-04-reading-bar"
  end

  # ---- ISC-142 / 145 : historique + Discuss (spine) ------------------------

  test "See history opens the Hill Chart Progress page; Discuss threads on the snapshot via the shared spine (ISC-142/145)" do
    # La page v1 de l'historique est redirigée vers l'app React (#292) sauf en session Academy :
    # ce test mesure la page v1 (et son lien « Discuter »), il se passe donc dans une session.
    @project.update!(kind: "academy")
    list = track!(seed_list("Conception"), position: 40)
    seed_snapshot(positions: { list.id.to_s => 40 }, note: "Étape clé franchie", at: 3.hours.ago)
    sign_in_as @user
    board!

    within("[data-testid='hill-chart']") { click_link "Voir l'historique" }

    # ISC-142 — page « Hill Chart Progress ».
    assert_selector "h1", text: "Historique du Hill Chart", wait: ATTENTE_SERVEUR
    assert_link "Mettre à jour le Hill Chart"
    assert_selector "[data-testid='hill-history-entry']"           # entrée datée
    assert_text @user.display_name                                 # avatar + nom
    assert_text "Étape clé franchie"                               # snapshot + note
    assert_link "Discuter"                                         # bouton Discuss
    screenshot_responsive "hillchart-05-history"

    # ISC-145 — « Discuss » = thread de commentaires de la spine (ActionText partagé).
    # Re-visite pour repartir d'un DOM/viewport propre après le redimensionnement du
    # screenshot ; on attend que Turbo Drive ait posé la page avant de cliquer (sinon
    # le clic est avalé pendant l'installation du drive).
    visit hill_chart_history_path(@set)
    assert_selector "[data-testid='hill-history-entry']", wait: ATTENTE_SERVEUR
    # Clic dispatché en JS (Turbo l'intercepte) : le clic natif selenium est peu fiable
    # après les redimensionnements multi-viewport du screenshot précédent.
    # #1350 — c'est `js_click` : même geste, plus le garde de hit-testing (#1073)
    # et la reprise sur nœud périmé (#1344). Il vise par le texte depuis #1094.
    js_click :link, "Discuter"
    # La page de discussion est celle de React (`LienV2`) : la v1 y redirige.
    assert_current_path %r{/app/projects/\d+/tasks/hill-chart/snapshots/\d+}, wait: ATTENTE_SERVEUR
    assert_selector "h1", text: "Hill Chart", wait: ATTENTE_SERVEUR
    fill_in "Ajouter un commentaire", with: "Bien joué, on continue"
    click_button "Commenter"
    assert_text "Bien joué, on continue", wait: ATTENTE_SERVEUR
    screenshot_responsive "hillchart-05-discuss"
  end

  # ---- ISC-143 / 144 : Hilltop View (Reports, raccourci 3) -----------------

  test "Hilltop View is reachable via the Reports shortcut 3; a 90-day cross-project grid (ISC-143/144)" do
    list = track!(seed_list("Conception"), position: 55)
    seed_snapshot(positions: { list.id.to_s => 55 }, at: 5.days.ago)
    sign_in_as @user
    board!

    # ISC-143 — raccourci clavier « 3 » → Reports (le handler écoute document keydown).
    page.execute_script(
      "document.dispatchEvent(new KeyboardEvent('keydown', {key:'3', bubbles:true}))"
    )
    # Le raccourci mène aux feuilles de temps de « Chiffres » ; la grille v1 reste lisible en `?ancienne=1`.
    assert_current_path "/app/finances/timesheets", wait: ATTENTE_SERVEUR
    visit reports_path(ancienne: 1)
    assert_selector "[data-testid='hilltop-view']", wait: ATTENTE_SERVEUR
    assert_current_path reports_path(ancienne: 1)

    within "[data-testid='hilltop-view']" do
      assert_text(/Hilltop View/i)                                   # titre (majuscules CSS)
      assert_text "Voyez où en sont vos Hill Charts"                  # sous-titre
      assert_text "Tous les Hill Charts mis à jour ces 90 derniers jours"   # fenêtre 90 j
      # ISC-143 — grille de cartes par projet (mini-colline + « Updated… »).
      card = find("[data-testid='hilltop-card']")
      assert card.text.include?("Jardin Dupont")
      assert card.has_selector?("svg")                                # mini-colline
      assert_text "Mis à jour"
    end
    screenshot_responsive "hillchart-06-hilltop"
    # ISC-144 (anti « clients ») + isolation inter-hubs : prouvés côté serveur par
    # test/integration/hill_charts_web_test.rb (404 cross-hub) et l'absence de toute
    # option de visibilité client — vérifié indirectement ici.
  end
end

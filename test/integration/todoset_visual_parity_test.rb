require "test_helper"

# Parité visuelle des TO-DOS — invariants de composition, relevés au
# `getComputedStyle` sur le vrai Basecamp le 2026-08-03
# (Reference/Basecamp/VISUAL-SPEC.md §9).
#
# Deux griefs mesurés. D'abord la DENSITÉ : leur ligne de tâche fait **28 px**
# (`padding: 2px 0`, texte 16/24, aucun séparateur) ; la nôtre en faisait 39,
# soit trois tâches de moins à l'écran sur une liste de dix. Ensuite le CADRE :
# leur `article.todolist` est transparente — pas de fond, pas de bordure, pas
# d'ombre — quand la nôtre était une carte blanche posée dans le panneau blanc.
class TodosetVisualParityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Préparation du terrain")
    3.times { |i| Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                     recordable: Todo.new, title: "Tâche #{i}") }
  end

  # Mesuré : leur H1 d'écran d'outil est en 24 px / poids 800. Le nôtre était en
  # 30/600 — plus gros et plus mou.
  test "le titre de l'écran est à leur échelle" do
    get todoset_path(@todoset, ancienne: 1)

    classes = css_select("h1").first["class"].to_s
    assert_includes classes, "text-2xl"
    assert_includes classes, "font-extrabold"
  end

  # Une carte blanche DANS le panneau blanc, c'est un cadre pour rien.
  test "une liste n'est pas une carte posée dans le panneau" do
    get todoset_path(@todoset, ancienne: 1)

    container = css_select("[data-testid=todolist-progress]").first.parent.parent.parent
    classes = container["class"].to_s
    assert_not_includes classes, "rounded-2xl"
    assert_not_includes classes, "shadow", "leur liste ne porte aucune ombre"
    assert_not_includes classes, "border ", "leur liste ne porte aucune bordure"
  end

  # CORRECTION du 2026-08-03. J'avais lu « 2/4 Completed » dans leur en-tête de
  # liste et remplacé notre camembert par cette fraction. Vérification à
  # l'écran : ce texte est le **libellé d'accessibilité** d'un
  # `span.todolist-progress` de 20 × 20 qui contient un `bc-pie-chart`. Il n'est
  # jamais rendu. Leur composition est **camembert de 20 px, puis le titre** —
  # ce que nous avions déjà.
  test "la progression est un camembert de 20 px, avant le titre" do
    get todoset_path(@todoset, ancienne: 1)

    progress = css_select("[data-testid=todolist-progress]").first
    assert progress, "la liste annonce sa progression"
    assert_includes progress["class"].to_s, "h-5", "20 px mesurés chez eux"
    assert_includes progress["class"].to_s, "w-5"
    assert_includes progress["style"].to_s, "conic-gradient", "un camembert, pas une fraction en chiffres"
    assert_match(/\d+\/\d+/, progress["title"].to_s, "la fraction reste, en libellé — comme leur texte accessible")

    # Comparaison sur le CORPS brut : `Nokogiri#to_s` réordonne les attributs,
    # si bien qu'un `index(noeud.to_s)` rend `nil` sur un nœud pourtant présent.
    # #791 — bornée à la zone de résultats : la barre de gestes groupés, en tête
    # de page, nomme les listes de destination avant qu'elles ne se rendent.
    body = response.body.split("data-print-content").last
    title = css_select("h2").find { |h| h.text.include?("Préparation") }
    assert title, "la liste doit porter son titre en h2"
    assert body.index("todolist-progress") < body.index("Préparation du terrain"),
      "le camembert précède le titre"
    assert_includes title["class"].to_s, "text-xl", "20 px mesurés chez eux"
    assert_includes title["class"].to_s, "font-extrabold", "poids 800 mesuré chez eux"
  end

  # LE point de l'outil : leur ligne fait 28 px. Une tâche n'est pas une carte,
  # c'est une ligne — et on en balaie vingt.
  test "une tâche est une ligne dense, pas une rangée aérée" do
    get todoset_path(@todoset, ancienne: 1)

    row = css_select("ul li.group").first
    assert row, "les tâches se rendent en liste"
    classes = row["class"].to_s
    assert_includes classes, "py-0.5", "2 px de padding vertical, comme eux"
    assert_not_includes classes, "py-1.5"

    checkbox_to_check = css_select("ul li.group span.h-5").first
    assert checkbox_to_check, "la case fait 20 px : au-delà, c'est elle qui impose la hauteur de ligne"
  end

  # ── #583 · le grip de ligne et les accomplies repliées ─────────────────────
  #
  # Second passage sur le vrai Basecamp, le 2026-08-03, à la VRAIE souris —
  # `dispatchEvent` ne déclenche pas leur `:hover` et `click()` ne monte pas
  # leur menu (VISUAL-SPEC §15). Deux écarts en sont sortis : le déclencheur de
  # ligne, `div.todolist__menu-button` de **16 × 28** en gouttière GAUCHE, que
  # nous n'avions pas du tout ; et « Hide completed », qui n'est pas un
  # interrupteur d'écran mais une LIGNE REPLIÉE au pied de CHAQUE liste.

  def complete(title, liste: @selected_list, par: @user)
    task = Recording.compose!(bucket: @project, creator: par, parent: liste,
                               recordable: Todo.new, title: title)
    task.recordable.complete!(by: par)
    task
  end

  test "chaque ligne porte un grip de 16 × 28 en gouttière gauche, invisible au repos" do
    get todoset_path(@todoset, ancienne: 1)

    grips = css_select("[data-testid=todo-line-menu]")
    assert_equal 3, grips.size, "le grip est sur TOUTES les lignes, pas sur une"

    classes = grips.first["class"].to_s
    assert_includes classes, "absolute", "position: absolute, mesuré chez eux"
    assert_includes classes, "left-0", "en gouttière GAUCHE — pas à droite"
    assert_includes classes, "h-7", "28 px de haut, mesurés"
    assert_includes classes, "w-4", "16 px de large, mesurés"
    assert_includes classes, "opacity-0", "invisible au repos, comme eux"
    assert_includes classes, "group-hover:opacity-100", "révélé au survol de la LIGNE"
    assert_includes classes, "group-focus-within:opacity-100",
      "et au clavier : au tactile comme au clavier, un survol n'existe pas"

    assert_equal "button", grips.first.name, "un bouton, pas un lien décoratif"
    assert_equal "false", grips.first["aria-expanded"], "il annonce l'état de son menu"
    assert_equal I18n.t("ui.todo_line_menu"), grips.first["aria-label"],
      "un libellé d'accessibilité, en français"
  end

  # La leçon de #576, payée sur le chat : notre `···` n'existait que sur NOS
  # lignes, si bien que survoler la ligne d'un autre ne donnait rien. Mesuré
  # chez eux sur 17 lignes de quatre auteurs : les 17 portent leur déclencheur.
  test "le grip est là même sur la tâche d'un autre" do
    other = users(:two)
    task = Recording.compose!(bucket: @project, creator: other, parent: @selected_list,
                               recordable: Todo.new, title: "Tâche d'un autre")
    task.recordable.assignees << other

    get todoset_path(@todoset, ancienne: 1)

    row = css_select("ul li.group").find { |li| li.text.include?("Tâche d'un autre") }
    assert row, "la tâche d'un autre se rend"
    assert_equal 1, row.css("[data-testid=todo-line-menu]").size,
      "pas de `if own` : le geste appartient à la ligne, pas à son auteur"
  end

  # Mesuré : leur icône est un GRIP VERTICAL À SIX POINTS, pas les trois points
  # horizontaux du `···` que nous posons partout ailleurs.
  test "l'icône du grip est six points en deux colonnes, pas trois en ligne" do
    get todoset_path(@todoset, ancienne: 1)

    points = css_select("[data-testid=todo-line-menu]").first.css("svg circle")
    assert_equal 6, points.size, "six points, mesurés chez eux"
    assert_equal 2, points.map { |c| c["cx"] }.uniq.size, "deux colonnes — c'est un grip"
    assert_equal 3, points.map { |c| c["cy"] }.uniq.size, "trois rangées"
  end

  # Franchise sur les fonctions. Leur menu porte SEPT gestes (Edit · Move ·
  # Copy — Insert a to-do — Archive · Delete) ; nos routes sont
  # `resources :todos, only: [:show, :update]` : de ces sept, l'app n'en a
  # AUCUN sur une ligne. Les poser serait six fonctions nouvelles, que la
  # boucle s'interdit. Le menu se borne donc à ce qui EXISTE, et ce test
  # verrouille la borne : un geste qui apparaît ici sans sa fonction est un
  # bouton qui ment.
  test "le menu de ligne ne porte que les gestes qui existent" do
    get todoset_path(@todoset, ancienne: 1)

    panel = css_select("[data-testid=todo-line-menu-panel]").first
    assert panel, "le grip ouvre un menu"
    task = @selected_list.children.where(recordable_type: "Todo").active.order(:created_at).first
    open = panel.css("[data-testid=todo-line-open]")
    assert_equal 1, open.size, "« Ouvrir » — la page de la tâche"
    assert_equal todo_path(task), open.first["href"]
    link = panel.css("[data-testid=todo-line-copy-link] input[data-clipboard-target=source]")
    assert_equal 1, link.size, "« Copier le lien »"
    assert_equal todo_url(task), link.first["value"],
      "le lien copié mène à la PAGE de la tâche, pas à l'écran qui la contient"

    text = panel.text.downcase
    # « Modifier » (T-d), « archiv » (T-e), « insérer » (T-f) puis « déplac »
    # (T-g) sont SORTIS de cette liste le 2026-08-05 : leurs fonctions existent.
    # La borne recule geste par geste, jamais avant. « supprim » y RESTE : notre
    # vocabulaire de fin de vie est « Mettre à la corbeille », pas « Supprimer ».
    [ "supprim", "dupliqu" ].each do |absent|
      assert_not_includes text, absent,
        "ce geste n'existe pas sur une ligne : l'annoncer serait promettre ce qu'on ne fait pas"
    end
  end

  # Le grip est ABSOLU : il vit dans la gouttière, donc hors du flux. La
  # densité de 29 px conquise par T-a ne doit pas payer son arrivée.
  test "le grip n'ajoute ni hauteur ni padding à la ligne" do
    get todoset_path(@todoset, ancienne: 1)

    row = css_select("ul li.group").first
    classes = row["class"].to_s
    assert_includes classes, "py-0.5", "toujours 2 px de padding vertical"
    assert_not_includes classes, "py-1"
    assert_includes classes, "relative", "la ligne est le repère de la gouttière"
    assert_includes classes, "pl-5", "la gouttière est une réserve à GAUCHE, pas une hauteur"
    assert_includes css_select("[data-testid=todo-line-menu]").first["class"].to_s, "absolute",
      "hors du flux : sans quoi il pousserait la case et le titre"
  end

  # Mesuré : leur survol est un aplat PLEINE LARGEUR de la voie, gouttière du
  # grip comprise — ni bordure, ni relief, ni décalage. Le nôtre était un
  # `rounded px-1.5` en retrait, qui laissait la gouttière hors de l'aplat.
  test "le survol d'une ligne couvre la voie entière, gouttière comprise" do
    get todoset_path(@todoset, ancienne: 1)

    classes = css_select("ul li.group").first["class"].to_s
    assert_includes classes, "hover:bg-loam-50", "un aplat, et rien d'autre"
    assert_not_includes classes, "rounded", "leur aplat n'a pas de rayon"
    assert_not_includes classes, "px-1.5", "en retrait, il laisserait la gouttière hors du fond"
    assert_not_includes classes, "hover:border"
    assert_not_includes classes, "hover:shadow", "ni relief"
    assert_not_includes classes, "translate", "ni décalage"
  end

  test "les accomplies d'une liste sont masquées derrière une ligne repliée" do
    complete("Commander les plants")

    get todoset_path(@todoset, ancienne: 1)

    assert_no_match(/Commander les plants/, response.body,
      "repliée, la ligne ne montre pas ce qu'elle replie")
    fold = css_select("[data-testid=todolist-completed-toggle-#{@selected_list.id}]").first
    assert fold, "la liste porte sa ligne repliée"
    assert_equal I18n.t("ui.n_accomplies", count: 1), fold.text.strip,
      "« N accomplies » — leur « 2 completed »"
    assert_equal "false", fold["aria-expanded"]
  end

  # « Une ligne de liste de plus, à la même densité que les autres » — c'est
  # tout le point du relevé : ce n'est pas un contrôle d'écran.
  test "la ligne repliée a la densité d'une ligne de tâche" do
    complete("Commander les plants")

    get todoset_path(@todoset, ancienne: 1)

    fold = css_select("[data-testid=todolist-completed-toggle-#{@selected_list.id}]").first.parent
    row = css_select("ul li.group").first
    %w[py-0.5 pl-5 relative flex items-center gap-2].each do |shared|
      assert_includes fold["class"].to_s, shared,
        "la ligne repliée se compose comme une ligne de tâche (#{shared})"
      assert_includes row["class"].to_s, shared
    end
    assert_equal 1, fold.css("span.h-5").size,
      "un chevron dans une boîte de 20 px, là où la tâche a sa case de 20 px"
  end

  test "déplier une liste ne déplie pas l'autre" do
    complete("Commander les plants")
    other = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Plantation d'automne")
    complete("Creuser les trous", liste: other)

    # #792 — les deux listes sont entièrement cochées, donc repliées par défaut.
    # Ce test parle du pli des ACCOMPLIES à l'intérieur d'une liste : on demande
    # donc à voir les listes terminées, sinon il n'y aurait plus rien à déplier.
    get todoset_path(@todoset, completed: [ @selected_list.id.to_s ], completed_lists: "1", ancienne: 1)

    assert_match "Commander les plants", response.body, "la liste dépliée montre ses accomplies"
    assert_no_match(/Creuser les trous/, response.body, "l'autre reste repliée")
    assert_equal I18n.t("ui.masquer_accomplies"),
      css_select("[data-testid=todolist-completed-toggle-#{@selected_list.id}]").first.text.strip,
      "dépliée, la ligne dit ce que le geste produit — micro-copie d'état du §6"
    assert_equal I18n.t("ui.n_accomplies", count: 1),
      css_select("[data-testid=todolist-completed-toggle-#{other.id}]").first.text.strip
  end

  test "une liste sans accomplie ne rend pas la ligne repliée" do
    get todoset_path(@todoset, ancienne: 1)

    assert_equal 0, css_select("[data-testid^=todolist-completed-toggle]").size,
      "il n'y a rien à replier : une ligne « 0 accomplie » serait du mobilier"
  end

  # Un seul mécanisme pour dire une seule chose. Le bouton global disait
  # « masquer les accomplies » pour TOUTES les listes à la fois — inutilisable
  # dès qu'on en a cinq, et contradictoire avec le pli par liste.
  test "le bouton global de masquage a disparu de l'en-tête d'écran" do
    complete("Commander les plants")

    get todoset_path(@todoset, ancienne: 1)

    assert_no_match(/hide_completed/, response.body,
      "le paramètre global ne doit plus être fabriqué nulle part")
    assert_equal 0, css_select("a[href*='hide_completed']").size
  end

  # ── #598 · T-c — le formulaire de création d'une tâche ─────────────────────
  #
  # Relevé chez eux le 2026-08-03 (compte 6223272, projet « Making a Podcast »,
  # `innerWidth: 616`) : le formulaire s'ouvre À LA PLACE de la ligne d'ajout,
  # montre la CASE de la future tâche (20 × 20, `border 1.5px`, rayon 20 %)
  # avant qu'elle existe, puis empile SIX `.field-row` dans une seule grille
  # libellé/valeur — libellés en 16 px / poids 700, un traitement unique pour
  # tous les champs.
  #
  # Chez nous il alignait TROIS dessins pour trois contrôles pairs : une
  # pastille bordée « Assigner la tâche », un `date_field_tag` natif nu affichant
  # « jj/mm/aaaa », un bouton — et deux champs seulement. La page tâche, elle,
  # portait DÉJÀ leur composition. C'est donc un RETRAIT de divergence : la
  # rangée devient un partiel, et les deux écrans le rendent.

  # La chaîne de classes de la grille, telle qu'elle n'existe qu'à un endroit.
  ROW = "grid-cols-[120px_1fr]"

  def formulaire
    css_select("[data-testid=todo-add-form]").first
  end

  test "la chaîne de classes de la rangée n'est écrite qu'à UN endroit" do
    holders = Dir[Rails.root.join("app/views/**/*.erb")]
      .select { |f| File.read(f).include?(ROW) }
      .map { |f| Pathname.new(f).relative_path_from(Rails.root).to_s }
      .sort

    assert_equal [ "app/views/todos/_field_row.html.erb" ], holders, <<~MSG
      La rangée libellé/valeur doit vivre dans UN partiel, rendu par la page tâche
      ET par le formulaire de création. Une seconde copie dérive : c'est exactement
      ce qui s'était produit entre les deux écrans avant #598.
    MSG
  end

  test "la page tâche et le formulaire de création rendent la MÊME rangée" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first

    get todo_path(task, ancienne: 1)
    page_rows = css_select("[data-testid=todo-field-row]")
    assert_operator page_rows.size, :>=, 3,
      "la page tâche rend ses CHAMPS dans la grille — les sous-tâches n'en font " \
      "plus partie depuis T-m : chez eux elles sont une section à part (steps), " \
      "et seul leur FORMULAIRE les présente en rangée"
    page_drawings  = page_rows.map { |r| r["class"].to_s }.uniq
    page_labels = page_rows.map { |r| r.css("dt").first["class"].to_s }.uniq
    assert_equal 1, page_drawings.size, "un seul dessin de rangée sur la page tâche"

    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)
    rows_form = formulaire.css("[data-testid=todo-field-row]")
    assert_equal 6, rows_form.size,
      "Assigné·e·s · Quand c'est fait · Échéance · Répéter · Notes · Sous-tâches — six rangées, une seule grille"

    # Égalité STRICTE de la chaîne, précédent `empty_state_registry_test.rb`, et
    # sur TOUTES les rangées des DEUX écrans : « à peu près la même » est
    # précisément l'état d'où l'on vient. Une rangée qui dérive en douce — un
    # `gap-3` au lieu du `gap-4` — est exactement ce que ce test doit voir.
    assert_equal page_drawings, rows_form.map { |r| r["class"].to_s }.uniq,
      "créer une tâche et l'éditer doivent se composer pareil, au caractère près"
    assert_equal page_labels, rows_form.map { |r| r.css("dt").first["class"].to_s }.uniq,
      "le libellé aussi : 14 px / gras / loam-700, des deux côtés"
    assert_includes page_drawings.first, ROW
  end

  # Chez eux à 616 px, le libellé passe AU-DESSUS de la valeur (`display: block`,
  # libellé 556 × 32 puis valeur 556 × 32). Le comportement vit dans la rangée,
  # donc les DEUX écrans en héritent — c'est tout l'intérêt du partiel.
  test "sous sm la rangée empile le libellé au-dessus de la valeur" do
    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)

    classes = formulaire.css("[data-testid=todo-field-row]").first["class"].to_s
    assert_match(/(\A| )grid( |\z)/, classes, "une grille, empilée par défaut")
    assert_match(/(\A| )sm:#{Regexp.escape(ROW)}( |\z)/, classes,
      "les deux colonnes n'apparaissent qu'à partir de sm")
    assert_no_match(/(\A| )#{Regexp.escape(ROW)}( |\z)/, classes,
      "sans variante, la colonne de 120 px écraserait la valeur en étroit")
  end

  # Un `<input>` d'une ligne tronque une phrase à l'œil dès la moitié ; eux
  # posent un `<textarea>` de 16 px, placeholder « Describe this to-do… ».
  test "le titre se saisit dans un textarea, pas dans un champ d'une ligne" do
    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)

    form = formulaire
    assert_includes form.css("textarea").map { |t| t["name"] }, "todo[title]",
      "leur champ de titre est un textarea — un titre de tâche est une phrase"
    assert_not_includes form.css("input").map { |i| i["name"] }, "todo[title]",
      "un champ d'une ligne tronque la phrase à l'œil dès la moitié"

    title = form.css("[data-testid=todo-add-title]").first
    assert_includes title["class"].to_s, "text-base", "16 px, mesurés chez eux"
    assert title.attributes.key?("required"),
      "sans JavaScript, c'est le navigateur qui refuse une tâche sans titre"
  end

  # « La forme de la future tâche est montrée avant qu'elle existe » — mais
  # cocher ce qui n'existe pas ne veut rien dire : la case est INERTE.
  test "le formulaire s'ouvre sur la case de la future tâche, inerte" do
    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)

    checkbox_to_check = formulaire.css("[data-testid=todo-add-checkbox]").first
    assert checkbox_to_check, "la case précède le champ de titre, comme chez eux"
    assert_equal "span", checkbox_to_check.name, "un span : ni input, ni bouton"

    # Les classes de la case d'une VRAIE ligne (`todosets/_todo_line` l. 26) :
    # 20 px, rayon 4 = 20 % de 20, bordure de 2 px.
    row = css_select("ul li.group span.h-5").first["class"].to_s.split
    %w[h-5 w-5 rounded border-2 border-loam-300].each do |shared|
      assert_includes checkbox_to_check["class"].to_s.split, shared,
        "la future tâche se montre à la forme des tâches (#{shared})"
      assert_includes row, shared
    end
  end

  # #600 — « Quand c'est fait » ajoute un sixième champ et un cinquième libellé,
  # en DEUXIÈME rangée de la grille, après les assigné·e·s : l'ordre relevé
  # trois fois chez eux (VISUAL-SPEC §17 formulaire et placeholders, §21 page
  # tâche), et le champ vit aux deux écrans.
  test "sept champs, six libellés dans la grille, et deux boutons pairs" do
    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)

    form = formulaire
    %w[todo-add-title todo-add-watchers todo-add-assignees todo-add-due todo-add-repeat
       todo-add-notes todo-add-subtask todo-add-submit todo-add-cancel].each do |marker|
      assert_equal 1, form.css("[data-testid=#{marker}]").size,
        "#{marker} doit être au formulaire, une fois"
    end

    assert_equal [ I18n.t("ui.assignee_a"), I18n.t("ui.quand_c_est_fait"), I18n.t("ui.echeance_le"),
                   I18n.t("ui.repeter"), I18n.t("ui.notes"), I18n.t("ui.sous_taches") ],
      form.css("[data-testid=todo-field-row] dt").map { |dt| dt.text.strip },
      "les libellés de la page tâche, dans le même ordre — et en français"

    # « Deux boutons PAIRS, même hauteur, même rayon, même échelle de texte —
    # seul le remplissage les distingue. » Notre registre `.btn` porte la
    # géométrie ; le test verrouille l'appariement, pas leurs 114,8 × 32.
    add = form.css("[data-testid=todo-add-submit]").first["class"].to_s.split.sort
    cancel = form.css("[data-testid=todo-add-cancel]").first["class"].to_s.split.sort
    assert_equal %w[btn btn-sm], (add & cancel),
      "même registre, même taille : c'est ça, deux boutons pairs"
    assert_equal %w[btn-primary],   add - cancel
    assert_equal %w[btn-secondary], cancel - add
  end

  test "la ligne d'ajout est le déclencheur, et s'efface quand le formulaire s'ouvre" do
    get todoset_path(@todoset, ancienne: 1)

    fallback = css_select("[data-testid=todo-add]").first
    assert fallback, "l'ajout vit dans la liste, replié"
    assert_nil fallback["open"], "au repos, la ligne seule"
    assert_includes fallback["class"].to_s, "group"

    trigger = css_select("[data-testid=todo-add-trigger]").first
    assert_equal "summary", trigger.name,
      "le repli est NATIF : ni contrôleur, ni bouton mort sans JavaScript"
    assert_includes trigger["class"].to_s, "group-open:hidden",
      "ouvert, la ligne-déclencheur ne reste pas affichée au-dessus du formulaire"
    assert_includes trigger["class"].to_s, "pl-5",
      "même gouttière que les lignes de tâche, sinon la colonne de gauche louvoie"

    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)
    assert_not_nil css_select("[data-testid=todo-add]").first["open"],
      "le paramètre serveur ouvre le repli — sans JavaScript, et pour la capture"
  end

  test "sans JavaScript, la création reste possible" do
    get todoset_path(@todoset, ancienne: 1)

    form = formulaire
    assert form, "le formulaire est dans le HTML SERVI, pas monté par un contrôleur"
    assert_equal todolist_todos_path(@selected_list), form["action"]
    assert_equal "post", form["method"].to_s.downcase
    assert_nil form["hidden"]

    cancel = css_select("[data-testid=todo-add-cancel]").first
    assert_equal "a", cancel.name, "« Annuler » ne soumet rien : c'est un lien"
    assert_equal todoset_path(@todoset, ancienne: 1), cancel["href"],
      "sans JavaScript il referme le repli en revenant sur l'écran sans le paramètre"
  end

  # « Il s'ouvre DANS la liste, comme chez eux » : un cadre autour l'en
  # détacherait, et rejouerait le motif que la règle du trait unique (#584) vient
  # de retirer partout ailleurs.
  test "le formulaire ne pose aucun cadre cumulé" do
    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)

    [ formulaire, css_select("[data-testid=todo-add]").first ].each do |block|
      classes = block["class"].to_s
      assert_not_includes classes, "shadow"
      assert_not_includes classes, "rounded"
      assert_no_match(/(\A| )border(\z| |-2|-4)/, classes)
    end
  end

  # Chez eux le formulaire RESTE ouvert après « Add this to-do » : remplir une
  # liste, c'est taper cinq tâches d'affilée, pas rouvrir cinq fois.
  test "après création, le formulaire de la MÊME liste se rouvre" do
    other = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Plantation d'automne")

    post todolist_todos_path(@selected_list), params: { todo: { title: "Commander les plants" } }
    assert_redirected_to todoset_path(@todoset, nouvelle_tache: @selected_list.id)
    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }

    open = css_select("[data-testid=todo-add][open]")
    assert_equal [ @selected_list.id.to_s ], open.map { |d| d["data-list-id"] },
      "la saisie en rafale rouvre CETTE liste — et n'ouvre pas celle d'à côté"
    assert_equal 0, css_select("[data-testid=todo-add][data-list-id='#{other.id}'][open]").size
  end

  # ---------------------------------------------------------------------------
  # T-d — L'ÉDITION INLINE (VISUAL-SPEC §17, relevé du 2026-08-05).
  #
  # Chez eux, « Edit » est le PREMIER geste du menu de ligne, et cliquer
  # remplace le `li.todo` par un `li.todos-form` : le MÊME formulaire que la
  # création, pré-rempli, method PATCH, boutons « Save » / « Never mind ».
  # Corriger deux mots d'une tâche ne doit pas coûter l'aller-retour
  # ligne → page tâche → retour.

  test "le menu d'une ligne s'ouvre sur « Modifier », avant « Ouvrir »" do
    get todoset_path(@todoset, ancienne: 1)

    panel = css_select("[data-testid=todo-line-menu-panel]").first
    edit = panel.css("[data-testid=todo-line-edit]").first
    assert edit, "le premier geste de leur menu est l'édition"
    assert_equal "a", edit.name, "un lien : l'édition s'ouvre côté serveur, sans JavaScript"

    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    assert_equal todoset_path(@todoset, edition: task.id, anchor: "edition-#{task.id}", ancienne: 1), edit["href"],
      "le paramètre serveur ouvre le formulaire en place — même mécanique que ?nouvelle_tache ; " \
      "l'ancre évite de remonter en haut d'écran, là où leur remplacement remote ne bouge pas"

    actions = panel.css("a").map { |a| a["data-testid"] }
    assert_equal "todo-line-edit", actions.first,
      "chez eux « Edit » ouvre le menu — « Ouvrir » et « Copier le lien » suivent"
  end

  test "« ?edition » remplace la ligne par le formulaire, pré-rempli" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    task.recordable.update!(due_on: Date.new(2026, 9, 1))
    task.recordable.assignee_ids = [ @user.id ]

    get todoset_path(@todoset, edition: task.id, ancienne: 1)

    form = css_select("[data-testid=todo-edit-form]").first
    assert form, "le formulaire d'édition se rend À LA PLACE de la ligne"
    assert_equal todo_path(task), form["action"]
    assert_includes css_select("[data-testid=todo-edit]").first["class"].to_s, "scroll-mt-24",
      "l'ancre du lien « Modifier » ne doit pas glisser la case et le titre sous les barres collantes"
    assert_equal "patch", form.css("input[name=_method]").first&.[]("value"),
      "chez eux : method override PATCH"

    title = form.css("textarea[name='todo[title]']").first
    assert_equal task.title, title.text.strip, "le titre arrive pré-rempli"

    assert_equal "2026-09-01", form.css("input[name='todo[due_on]']").first["value"],
      "l'échéance arrive pré-remplie"
    # ISC-894 — les assigné·e·s arrivent en JETONS du sélecteur partagé, plus en
    # cases cochées : le formulaire d'édition doit rouvrir avec ce qui était
    # choisi, sinon « Enregistrer » effacerait l'assignation. Le jeton porte son
    # champ caché, et le `<select>` de secours a la même personne sélectionnée —
    # les deux voies (avec et sans JavaScript) sont vérifiées.
    tokens = form.css("[data-testid=todo-edit-assignee-token] input[name='todo[assignee_ids][]']")
    assert_equal [ @user.id.to_s ], tokens.map { |j| j["value"] },
      "les assignés arrivent posés en jetons"
    fallback = form.css("[data-testid=todo-edit-assignee-fallback] option[selected]")
    assert_equal [ @user.id.to_s ], fallback.map { |o| o["value"] },
      "et le secours sans JavaScript les a sélectionnés"

    # La ligne, elle, n'est plus là : plus AUCUN lien vers la tâche (ni le
    # titre, ni le « Ouvrir » de son menu — le li entier a cédé sa place).
    assert_equal 0, css_select("ul li.group a[href='#{todo_path(task)}']").size,
      "le formulaire REMPLACE la ligne — il ne s'ajoute pas dessous"
    # Les autres lignes, intactes (le titre et le menu font DEUX liens).
    other = @selected_list.children.where(recordable_type: "Todo").order(:created_at).second
    assert_equal 2, css_select("ul li.group a[href='#{todo_path(other)}']").size
  end

  test "l'édition se compose comme la création — même grille, mêmes boutons pairs" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first

    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)
    creation_rows = formulaire.css("[data-testid=todo-field-row]").map { |r| r["class"].to_s }.uniq

    get todoset_path(@todoset, edition: task.id, ancienne: 1)
    form = css_select("[data-testid=todo-edit-form]").first
    edition_rows = form.css("[data-testid=todo-field-row]").map { |r| r["class"].to_s }.uniq
    assert_equal 6, form.css("[data-testid=todo-field-row]").size,
      "Assigné·e·s · Quand c'est fait · Échéance · Répéter · Notes · Sous-tâches — les mêmes six rangées"
    assert_equal creation_rows, edition_rows,
      "créer et éditer rendent la MÊME rangée, au caractère près — c'est le partiel partagé qui le garantit"

    save = form.css("[data-testid=todo-edit-submit]").first
    cancel     = form.css("[data-testid=todo-edit-cancel]").first
    assert_equal I18n.t("ui.enregistrer"), save["value"]
    assert_equal "a", cancel.name, "« Annuler » ne soumet rien : c'est un lien"
    assert_equal todoset_path(@todoset, ancienne: 1), cancel["href"],
      "sans JavaScript, il referme l'édition en revenant sur l'écran sans le paramètre"
    assert_equal %w[btn btn-sm], (save["class"].to_s.split.sort & cancel["class"].to_s.split.sort),
      "deux boutons pairs, comme à la création"
  end

  test "la case du formulaire d'édition montre l'état RÉEL de la tâche" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    task.recordable.complete!(by: @user)

    get todoset_path(@todoset, edition: task.id, completed: [ @selected_list.id ], ancienne: 1)

    checkmark = css_select("[data-testid=todo-edit-checkbox]").first
    assert checkmark, "une accomplie s'édite aussi — le grip vit sur TOUTES les lignes (§15)"
    # Finitions 2026-08-05 — la case d'édition est devenue le VRAI contrôle :
    # l'état réel se dit par `checked`, plus par une teinte de span.
    assert_equal "checkbox", checkmark["type"], "un input, pas un span — un contrôle inerte est un bouton qui ment (#598)"
    assert checkmark.attributes.key?("checked"), "la case d'une accomplie arrive COCHÉE à l'édition"
  end

  # ---------------------------------------------------------------------------
  # T-e — LA FIN DE VIE D'UNE LIGNE (VISUAL-SPEC §17). Archiver et Mettre à la
  # corbeille sont leur troisième groupe de menu ; la spine les portait déjà sur
  # les pages d'item (`shared/_recording_management`). Même vocabulaire, mêmes
  # routes — le menu de ligne n'invente RIEN, il rend atteignable ce qui existe.

  test "le menu de ligne porte Archiver et Mettre à la corbeille, par la spine" do
    get todoset_path(@todoset, ancienne: 1)
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    panel = css_select("[data-testid=todo-line-menu-panel]").first

    archive = panel.css("[data-testid=todo-line-archive]").first
    assert archive, "archiver est un geste de ligne chez eux (groupe 3)"
    form_archive = archive.name == "form" ? archive : archive.ancestors("form").first
    assert_equal archive_recording_path(task), form_archive["action"],
      "la MÊME route spine que le menu ··· des pages d'item — pas un contrôleur parallèle"

    # Finitions 2026-08-05 — la Corbeille ne COMMET plus depuis le panneau :
    # c'est un LIEN vers sa carte de confirmation (règle : toute suppression
    # confirme). La route spine, elle, vit dans la carte — même destination.
    trash = panel.css("[data-testid=todo-line-trash]").first
    assert trash, "mettre à la corbeille aussi"
    assert_equal "a", trash.name, "un lien vers la carte, pas un bouton qui commet"
    assert_includes trash["href"], "corbeille=#{task.id}"

    get todoset_path(@todoset, corbeille: task.id, ancienne: 1)
    form_trash = css_select("#corbeille-#{task.id} form[action='#{trash_recording_path(task)}']").first
    assert form_trash, "le VRAI bouton vit dans la carte, sur la MÊME route spine que le ··· des pages d'item"

    # Le retour : ces deux gestes reviennent à la LISTE, pas au projet — le
    # champ caché `retour=todoset` le dit au contrôleur spine.
    [ form_archive, form_trash ].each do |f|
      assert_equal "todoset", f.css("input[name=retour]").first&.[]("value"),
        "depuis la liste, on reste sur la liste"
    end
  end

  test "le panneau du menu porte ses groupes séparés par des filets, et s'aligne à droite" do
    get todoset_path(@todoset, ancienne: 1)
    panel = css_select("[data-testid=todo-line-menu-panel]").first

    groups = panel.css("[data-testid=todo-line-menu-group]")
    assert_equal 4, groups.size,
      "édition · gestes à nous · insertion · fin de vie — leur §17 en porte 3, " \
      "le groupe en plus est le nôtre (Ouvrir · Copier le lien)"
    with_rule = groups.select { |g| g["class"].to_s.match?(/(\A| )border-t( |\z)/) }
    assert_equal 3, with_rule.size, "le filet sépare les groupes : un trait de moins que de groupes"
    assert_not_includes groups.first["class"].to_s, "border-t",
      "le premier groupe n'a rien au-dessus de lui à séparer"

    classes = panel["class"].to_s
    assert_includes classes, "right-0",
      "§17 : leur panneau s'aligne au bord DROIT de la voie, pas sous le grip"
    assert_not_includes classes, "left-0"
  end

  test "l'ordre du menu suit le leur : Modifier ouvre, l'insertion précède la fin de vie" do
    get todoset_path(@todoset, ancienne: 1)
    panel = css_select("[data-testid=todo-line-menu-panel]").first

    testids = panel.css("a[data-testid], button[data-testid], [type=submit][data-testid]")
      .map { |el| el["data-testid"] }.reject { |t| t == "todo-line-menu-group" }
    # `todo-line-nest` (« Ranger sous une tâche… », 2026-08-28) est un geste À
    # NOUS : Basecamp ne l'a pas. Il vit donc dans NOTRE groupe, avec « Ouvrir »
    # et « Copier le lien », et surtout PAS dans leur trio de tête — cet
    # ordre-là est mesuré, et on ne le bouscule pas pour y glisser une idée
    # maison. C'est exactement ce que cette probe est là pour empêcher.
    assert_equal %w[todo-line-edit todo-line-move todo-line-copy todo-line-open
                    todo-line-copy-link-btn todo-line-nest todo-line-up-next-add todo-line-insert
                    todo-line-archive todo-line-trash],
      testids.grep(/\Atodo-line-/),
      "chez eux : [Edit · Move · Copy] [Insert a to-do] [Archive · Delete] — leur " \
      "groupe 1 au complet en tête, l'insertion avant-dernière, la fin de vie ferme"
  end

  test "le menu de ligne marque et démarque une tâche prioritaire" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    get todoset_path(@todoset, ancienne: 1)
    row = css_select("ul li.group").find { |li| li.css("a").any? { |a| a["href"] == todo_path(task) } }
    button = row.css("[data-testid=todo-line-up-next-add]").first
    assert button, "« Mettre dans les tâches prioritaires » s'offre depuis le menu"
    assert_equal toggle_up_next_path(task), button.ancestors("form").first["action"]

    patch toggle_up_next_path(task), headers: { "HTTP_REFERER" => todoset_path(@todoset) }
    assert_redirected_to todoset_path(@todoset), "on reste sur la liste"
    assert UpNextItem.exists?(user: @user, recording: task)

    get todoset_path(@todoset, ancienne: 1)
    row = css_select("ul li.group").find { |li| li.css("a").any? { |a| a["href"] == todo_path(task) } }
    assert row.css("[data-testid=todo-line-up-next-remove]").first, "le libellé bascule"

    patch toggle_up_next_path(task), headers: { "HTTP_REFERER" => todoset_path(@todoset) }
    assert_not UpNextItem.exists?(user: @user, recording: task)
  end

  test "une tâche cochée n'offre pas le geste prioritaire" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    task.recordable.complete!(by: @user)
    get todoset_path(@todoset, completed: [ @selected_list.id ], ancienne: 1)
    forms = css_select("form[action='#{toggle_up_next_path(task)}']")
    assert_empty forms
  end

  # ---------------------------------------------------------------------------
  # T-i — LES PASTILLES DE LA LIGNE (VISUAL-SPEC §18). Chez eux, la ligne est
  # [case] [titre] puis les pastilles DANS LE FLUX, collées au titre — la voie
  # droite reste vide : commentaires (le nombre), notes (icône), assigné
  # (avatar + « Prénom I. »), échéance (icône calendrier + date). Et une
  # accomplie se dit par sa case et sa teinte — PAS de line-through (mesuré).

  test "les pastilles suivent le titre dans le flux : commentaires, notes, assigné, échéance" do
    @user.update!(full_name: "Nora Petit")
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    task.recordable.update!(due_on: Date.new(2026, 9, 10), notes: "<div>Le plan.</div>")
    task.recordable.assignee_ids = [ @user.id ]
    2.times { |i| Recording.compose!(bucket: @project, creator: @user, parent: task,
                                     recordable: Comment.new(body: "<div>Mot #{i}.</div>")) }

    get todoset_path(@todoset, ancienne: 1)
    row = css_select("ul li.group").find { |li| li.css("a").any? { |a| a["href"] == todo_path(task) } }

    comments = row.css("[data-testid=todo-line-comments]").first
    assert comments, "la discussion se voit depuis la liste"
    assert_equal "2", comments.text.strip, "le NOMBRE de commentaires, pas un pictogramme muet"

    assert row.css("[data-testid=todo-line-notes-icon]").first,
      "une tâche qui porte des notes le dit d'une icône (mesuré : « Signup page »)"

    assigned = row.css("[data-testid=todo-line-assignee]").first
    assert assigned, "l'assigné est une pastille, pas un avatar muet"
    assert assigned.text.include?("Nora P."), "« Prénom I. », comme « Cheryl W. » — texte : #{assigned.text.strip.inspect}"
    assert_not_includes assigned.text, "Nora Petit", "le nom complet reste au title, pas dans la pastille"
    assert assigned.css("[data-testid=avatar], .avatar, span").any?,
      "l'avatar reste DANS la pastille (hasAvatarImg mesuré chez eux)"

    due = row.css("[data-testid=todo-line-due]").first
    assert due, "l'échéance est une pastille"
    assert due.css("svg").first, "avec son icône calendrier (mesuré « 📅 Wed, Jun 10 »)"

    body = row.to_s
    assert body.index("todo-line-comments") < body.index("todo-line-notes-icon"),
      "l'ordre observé : commentaires · notes · assigné · échéance"
    assert body.index("todo-line-notes-icon") < body.index("todo-line-assignee")
    assert body.index("todo-line-assignee") < body.index("todo-line-due")

    assert_no_match(/↳/, body,
      "leur ligne ne compte pas les sous-tâches — la nôtre n'invente plus ce compteur")
  end

  test "sans matière, pas de pastille — la ligne nue reste nue" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).second

    get todoset_path(@todoset, ancienne: 1)
    row = css_select("ul li.group").find { |li| li.css("a").any? { |a| a["href"] == todo_path(task) } }

    %w[todo-line-comments todo-line-notes-icon todo-line-due].each do |absent|
      assert_equal 0, row.css("[data-testid=#{absent}]").size,
        "#{absent} sans matière serait du mobilier"
    end
  end

  test "une accomplie se dit par la case et la teinte — pas par la rature" do
    complete("Faite et bien faite")

    get todoset_path(@todoset, completed: [ @selected_list.id ], ancienne: 1)
    row = css_select("ul li.group").find { |li| li.text.include?("Faite et bien faite") }

    title = row.css("a[href*='/todos/']").find { |a| a.text.include?("Faite") }
    assert_not_includes title["class"].to_s, "line-through",
      "mesuré chez eux : text-decoration none — l'état se dit par la case et la teinte"
    assert_includes title["class"].to_s, "text-loam-400", "la teinte atténuée reste"
  end

  # ---------------------------------------------------------------------------
  # T-j — LE HILL CHART AU RELEVÉ (VISUAL-SPEC §19, mesuré sur leur Cursus) :
  # une SURFACE teintée rayon 8, sans bordure ni ombre ni titre-mobilier —
  # l'AUTEUR du snapshot en haut-gauche ; labels d'axe 11px/400 discrets ;
  # « Update » BORDÉ ; pied en trois zones [bouton | statut centré | pager].

  def follow_list
    @selected_list.recordable.update!(tracked_on_hill: true, hill_position: 30)
    Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                       recordable: HillChartSnapshot.new(positions: { @selected_list.id.to_s => 30 }))
  end

  test "le bloc Hill Chart est une surface, pas une carte — et porte l'auteur, pas un titre" do
    follow_list
    get todoset_path(@todoset, ancienne: 1)

    block = css_select("[data-testid=hill-chart]").first
    assert block, "une liste suivie rend le bloc"
    classes = block["class"].to_s
    assert_not_includes classes, "border", "mesuré : AUCUNE bordure"
    assert_not_includes classes, "shadow", "mesuré : AUCUNE ombre"
    assert_not_includes classes, "rounded-2xl", "mesuré : rayon 8, pas 16"
    assert_includes classes, "rounded-lg"
    assert_includes classes, "bg-loam-50", "une SURFACE teintée, pas une carte blanche"

    assert_equal 0, block.css("h2").size, "pas de titre « HILL CHART » chez eux — du mobilier"
    author = block.css("[data-testid=hill-author]").first
    assert author, "en haut-gauche vit l'AUTEUR du snapshot"
    assert_includes author.text, @user.display_name
  end

  test "les labels d'axe sont discrets sous les versants, le bouton est bordé, le pager est là" do
    follow_list
    get todoset_path(@todoset, ancienne: 1)
    block = css_select("[data-testid=hill-chart]").first

    labels = block.css("[data-testid=hill-axis-labels]").first
    assert labels, "les deux versants sont nommés"
    assert_includes labels["class"].to_s, "text-xs", "11 px mesurés chez eux ; notre plancher est 13 px (redesign 2026-10-24)"
    assert_not_includes labels["class"].to_s, "uppercase", "casse de phrase chez eux, pas des capitales"
    assert_not_includes labels["class"].to_s, "font-semibold"
    assert_includes labels["class"].to_s, "justify-around",
      "centrés SOUS chaque versant (x≈385/835), pas aux coins extrêmes"

    update = block.css("a").find { |a| a.text.strip == I18n.t("ui.hill_update") }
    assert_includes update["class"].to_s, "btn-secondary",
      "leur « Update » est un bouton BORDÉ — pas le primaire plein"

    pager = block.css("[data-testid=hill-pager-nav]").first
    assert pager, "le pager ‹ n/m › vit en bas-droit, même à 1/1 (mesuré)"
    assert_includes pager.text, "1/1"
  end

  # T-j — LA PASTILLE DE SOUS-TÂCHES (VISUAL-SPEC §19) : « ✔ n/m » au chrome
  # des autres pastilles. T-i l'avait retirée sur la foi des lignes du Podcast —
  # qui n'avaient pas de sous-tâches. L'absence n'était pas une preuve.
  test "une tâche à sous-tâches porte « n/m » avec sa coche" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    two = %w[Creuser Pailler].map do |t|
      Recording.compose!(bucket: @project, creator: @user, parent: task,
                         recordable: Todo.new, title: t)
    end
    two.first.recordable.complete!(by: @user)

    get todoset_path(@todoset, ancienne: 1)
    row = css_select("ul li.group").find { |li| li.css("a").any? { |a| a["href"] == todo_path(task) } }

    badge = row.css("[data-testid=todo-line-subtasks]").first
    assert badge, "les sous-tâches se voient depuis la liste — « ✔ 0/2 » mesuré sur leur Cursus"
    assert_equal "1/2", badge.text.strip, "FAIT/total, pas le total seul"
    assert badge.css("svg").first, "l'icône coche, mesurée (~17 px)"

    other = @selected_list.children.where(recordable_type: "Todo").order(:created_at).second
    bare = css_select("ul li.group").find { |li| li.css("a").any? { |a| a["href"] == todo_path(other) } }
    assert_equal 0, bare.css("[data-testid=todo-line-subtasks]").size, "sans sous-tâche, pas de pastille"
  end

  # T-j — l'EN-TÊTE de liste doit respirer à 390 : la rangée wrappe, le lien
  # Hill Chart passe dessous au lieu d'écraser le titre (défaut nommé en T-a).
  test "l'en-tête de liste wrappe : le lien Hill ne comprime plus le titre" do
    get todoset_path(@todoset, ancienne: 1)

    title = css_select("h2").find { |h| h.text.include?("Préparation") }
    row = title.parent.parent
    assert_includes row["class"].to_s, "flex-wrap",
      "à 390, le lien « Suivre sur le Hill Chart » passe SOUS le titre au lieu de l'écraser"
  end


  # ---------------------------------------------------------------------------
  # T-k — LA PAGE DE LISTE (relevé du 2026-08-05 sur « Newsletter updates »).
  # Chez eux, chaque titre de liste est un permalien (`a.todolist__permalink`)
  # vers /todolists/<id> : H1 au gabarit d'écran, camembert + fraction RENDUE
  # (« 2/4 Completed »), les restantes avec leur grip, l'ajout, les accomplies
  # visibles SANS pli, et — fonction nouvelle chez nous — la liste se COMMENTE.

  test "le titre d'une liste est un permalien vers sa page" do
    get todoset_path(@todoset, ancienne: 1)

    title = css_select("h2").find { |h| h.text.include?("Préparation") }
    link = title.css("a").first
    assert link, "chez eux, a.todolist__permalink — le titre mène à la page de la liste"
    assert_equal todolist_path(@selected_list), link["href"]
  end

  test "la page de liste : gabarit d'écran, fraction rendue, lignes à grip, accomplies sans pli" do
    complete("Déjà faite")

    get todolist_path(@selected_list, ancienne: 1)
    assert_response :success

    h1 = css_select("h1").first
    assert_includes h1.text, "Préparation du terrain"
    assert_includes h1["class"].to_s, "font-extrabold", "le gabarit d'écran d'outil, comme leur H1"

    fraction = css_select("[data-testid=todolist-fraction]").first
    assert fraction, "camembert + fraction — RENDUE ici, contrairement au todoset"
    assert_includes fraction.text, "1/4"

    assert_equal 4, css_select("ul li.group").size, "toutes les lignes, restantes ET accomplies"
    assert_operator css_select("[data-testid=todo-line-menu]").size, :>=, 4,
      "le grip vit aussi sur la page de liste (mesuré)"
    assert_equal 0, css_select("[data-testid=todolist-completed-toggle-#{@selected_list.id}]").size,
      "les accomplies sont VISIBLES d'office — pas de pli sur cette page (mesuré)"

    assert css_select("[data-testid=todo-add]").first, "la ligne d'ajout, comme sur le todoset"
  end

  test "une liste se commente — par la spine, comme n'importe quel recording" do
    get todolist_path(@selected_list, ancienne: 1)
    form = css_select("[data-testid=recording-comments] form").first
    assert form, "le pied de page porte le composeur de commentaire (mesuré : comments-balloon)"
    assert_equal todolist_comments_path(@selected_list), form["action"]

    assert_difference -> { Comment.count }, 1 do
      post todolist_comments_path(@selected_list), params: { comment: { body: "<div>Belle liste.</div>" } }
    end
    assert_redirected_to todolist_path(@selected_list)
    get todolist_path(@selected_list, ancienne: 1)
    assert_match "Belle liste", response.body
  end

  test "une liste vide n'affiche QUE son invitation — pas de bloc d'état vide" do
    empty = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                              recordable: Todolist.new, title: "Toute neuve")

    get todoset_path(@todoset, ancienne: 1)
    block = css_select("[data-testid=todo-add][data-list-id='#{empty.id}']").first
    assert block, "l'ajout est là"
    container = block.parent
    assert_equal 0, container.css("[data-testid=empty-state]").size,
      "mesuré sur List 1 : leur liste vide ne rend RIEN d'autre que « Add a to-do » — "       "le bloc d'état vide était une supposition d'avant la mesure"
  end


  # ---------------------------------------------------------------------------
  # T-l — LE MENU D'EN-TÊTE DE LISTE (VISUAL-SPEC §20) : un grip de 40×28 en
  # gouttière gauche de l'en-tête, un panneau au dessin du menu de ligne, et
  # TROIS gestes qui existent : Modifier (l'UI du rename), Insérer une tâche
  # EN TÊTE (putPlaceholderAtStartOfList chez eux), Archiver (spine, EN BLOC).
  # Move/Copy de liste et « Add a group » : externalisés en issues.

  test "chaque en-tête de liste porte son grip, plus large que celui des lignes" do
    get todoset_path(@todoset, ancienne: 1)

    grips = css_select("[data-testid=todolist-menu]")
    assert_equal 1, grips.size, "un par liste"
    classes = grips.first["class"].to_s
    assert_includes classes, "absolute"
    assert_includes classes, "left-0"
    assert_includes classes, "w-4",
      "leur grip d'en-tête fait 40 px parce que LEUR gouttière en fait 40 ; la nôtre " \
      "fait 20 (pl-5) — le grip prend le registre de nos grips de ligne, écart consigné"
    assert_includes classes, "opacity-0", "invisible au repos, comme eux"

    panel = css_select("[data-testid=todolist-menu-panel]").first
    groups = panel.css("[data-testid=todolist-menu-group]")
    assert_equal 3, groups.size, "Modifier — Insérer en tête — Archiver"
    assert_includes panel["class"].to_s, "right-0", "aligné au bord droit, comme le menu de ligne"

    testids = panel.css("a[data-testid], button[data-testid], [type=submit][data-testid]")
      .map { |el| el["data-testid"] }
    assert_equal %w[todolist-menu-edit todolist-menu-move todolist-menu-copy todolist-menu-insert todolist-menu-archive],
      testids.grep(/\Atodolist-menu-(edit|move|copy|insert|archive)\z/),
      "le menu ne montre que les gestes qui existent — les groupes arrivent par la PR #670"
  end

  test "« ?edition_liste » remplace l'en-tête par le formulaire de renommage" do
    get todoset_path(@todoset, edition_liste: @selected_list.id, ancienne: 1)

    form = css_select("[data-testid=todolist-edit-form]").first
    assert form, "le formulaire se rend à la place de l'en-tête"
    assert_equal rename_todolist_path(@selected_list), form["action"]
    assert_equal @selected_list.title, form.css("input[name='todolist[title]']").first["value"],
      "le titre arrive pré-rempli"
    assert form.css("[data-testid=todolist-edit-description]").first,
      "la description s'édite ici aussi — le rename la portait déjà"
    cancel = form.css("[data-testid=todolist-edit-cancel]").first
    assert_equal todoset_path(@todoset, ancienne: 1), cancel["href"]

    # L'en-tête normal (camembert + titre-lien) n'est plus là pour CETTE liste.
    assert_equal 0, css_select("h2 a[href='#{todolist_path(@selected_list)}']").size
  end

  test "« ?insertion_tete » ouvre le formulaire AVANT la première ligne, la tâche naît en tête" do
    get todoset_path(@todoset, insertion_tete: @selected_list.id, ancienne: 1)

    form = css_select("[data-testid=todo-insert-form]").first
    assert form, "le même formulaire d'insertion que T-f"
    assert_equal "1", form.css("input[name=en_tete]").first&.[]("value")

    body = response.body
    first = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    assert body.index("todo-insert-form") < body.index(%(href="#{todo_path(first)}")),
      "le formulaire est AVANT la première ligne — putPlaceholderAtStartOfList"

    post todolist_todos_path(@selected_list), params: { en_tete: "1", todo: { title: "Première désormais" } }
    todos = @selected_list.children.where(recordable_type: "Todo").active.order(:position, :created_at)
    assert_equal "Première désormais", todos.first.title, "la tâche naît EN TÊTE"
  end

  test "archiver une liste : EN BLOC, et retour à l'écran To-dos" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first

    patch archive_recording_path(@selected_list), params: { retour: "todoset" }
    assert_redirected_to todoset_path(@todoset)

    assert_equal "archived", @selected_list.reload.status
    assert_equal "archived", task.reload.status,
      "ISC-363 : la liste emmène ses tâches — sinon la recherche et l'API montrent des actives orphelines"

    # La racine des Tâches mène à React : la page v1 se lit en `?ancienne=1`.
    get response.location, params: { ancienne: 1 }
    assert_equal 0, css_select("h2 a[href='#{todolist_path(@selected_list)}']").size, "la liste a quitté l'écran"
  end


  # ---------------------------------------------------------------------------
  # #647 — DÉPLACER une LISTE vers un autre projet (VISUAL-SPEC §20, leur
  # « Move » en `desktop-modal`). La liste EST enfant de racine d'outil : c'est
  # `move_to_project!` de la spine qui la déménage, pas une seconde mécanique.
  # Ce qui devait s'ajouter : la carte en place, l'atterrissage AU PIED, et le
  # retour sur l'écran To-dos SOURCE (après le geste, `parent` est la cible).

  # Un projet cible équipé, avec deux listes déjà là.
  def project_with_lists(name, titles)
    project = Project.create!(hub: @hub, name: name, kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    set = project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    titles.each do |title|
      Recording.compose!(bucket: project, creator: @user, parent: set, recordable: Todolist.new, title: title)
    end
    [ project, set ]
  end

  test "le menu d'en-tête porte « Déplacer », qui ouvre la carte en place" do
    get todoset_path(@todoset, ancienne: 1)

    move = css_select("[data-testid=todolist-menu-panel]").first.css("[data-testid=todolist-menu-move]").first
    assert move, "« Move » accompagne « Edit » dans leur premier groupe (§20)"
    assert_equal "a", move.name, "un lien serveur, comme Modifier"
    assert_equal todoset_path(@todoset, deplacement_liste: @selected_list.id, anchor: "deplacement-liste-#{@selected_list.id}", ancienne: 1),
      move["href"]
  end

  test "« ?deplacement_liste » ouvre un select de PROJETS, le courant exclu" do
    other_project, = project_with_lists("Rucher", [ "Essaims" ])

    get todoset_path(@todoset, deplacement_liste: @selected_list.id, ancienne: 1)

    form = css_select("[data-testid=todolist-move-form]").first
    assert form, "le déplacement s'ouvre en place, sous l'en-tête"
    assert_equal move_recording_path(@selected_list), form["action"],
      "la MÊME route spine que le déplacement d'un message — étendue, pas doublée"
    assert_equal "patch", form.css("input[name=_method]").first&.[]("value")

    select = form.css("select[name=target_project_id]").first
    assert select, "la destination d'une LISTE est un PROJET, pas une liste"
    assert select.attributes.key?("required"),
      "sans choix, le navigateur refuse — l'équivalent natif de leur submit désactivé"

    values = select.css("option").map { |o| o["value"] }.compact.reject(&:empty?)
    assert_includes values, other_project.id.to_s
    assert_not_includes values, @project.id.to_s,
      "le projet COURANT est exclu — y déplacer la liste ne la déplacerait nulle part"

    assert_equal "todoset", form.css("input[name=retour]").first&.[]("value")
    cancel = form.css("[data-testid=todolist-move-cancel]").first
    assert_equal todoset_path(@todoset, ancienne: 1), cancel["href"]

    # L'en-tête RESTE au-dessus : la carte s'ajoute, elle ne remplace pas.
    assert_equal 1, css_select("h2 a[href='#{todolist_path(@selected_list)}']").size
  end

  test "un projet SANS outil To-dos reste offert — l'outil s'installe à l'arrivée" do
    bare = Project.create!(hub: @hub, name: "Tout nu", kind: "circle", creator: @user)
    bare.project_memberships.create!(user: @user)

    get todoset_path(@todoset, deplacement_liste: @selected_list.id, ancienne: 1)
    values = css_select("[data-testid=todolist-move-form] select option").map { |o| o["value"] }
    assert_includes values, bare.id.to_s,
      "l'exclure rendrait le geste plus étroit que la spine, sur un détail invisible"

    patch move_recording_path(@selected_list), params: { target_project_id: bare.id }

    @selected_list.reload
    assert_equal bare.id, @selected_list.bucket_id
    assert_equal "Todoset", @selected_list.parent.recordable_type, "landing_parent_in a installé l'outil"
    assert bare.tools.exists?(kind: "todoset")
  end

  test "déplacer une liste : TOUTE la descendance change de projet, et l'ordre reste le sien" do
    target, set_target = project_with_lists("Rucher", [ "Essaims", "Hausses" ])
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    subtask = Recording.compose!(bucket: @project, creator: @user, parent: task,
                                    recordable: Todo.new, title: "Sous-tâche")
    task.comment!(creator: @user, body: "<div>un commentaire</div>")
    @selected_list.comment!(creator: @user, body: "<div>un mot sur la liste</div>")

    patch move_recording_path(@selected_list), params: { target_project_id: target.id, retour: "todoset" }

    @selected_list.reload
    assert_equal set_target.id, @selected_list.parent_id, "la liste passe sous le todoset du projet cible"
    assert_equal target.id, @selected_list.bucket_id
    descendants = [ task, subtask, *task.children, *@selected_list.children ].uniq
    assert_equal [ target.id ], descendants.map { |r| r.reload.bucket_id }.uniq,
      "tâches, sous-tâches ET commentaires suivent — sinon ils restent visibles aux membres du projet source"

    target_lists = set_target.children.where(recordable_type: "Todolist").active.order(:position, :created_at)
    assert_equal [ "Essaims", "Hausses", @selected_list.title ], target_lists.map(&:title),
      "l'arrivante atterrit AU PIED : sa date de création la rangerait au milieu d'un ordre qui n'est pas le sien"
  end

  test "« retour=todoset » ramène à l'écran To-dos SOURCE, pas à celui d'arrivée" do
    target, set_target = project_with_lists("Rucher", [ "Essaims" ])

    patch move_recording_path(@selected_list), params: { target_project_id: target.id, retour: "todoset" }

    assert_redirected_to todoset_path(@todoset)
    assert_not_equal todoset_path(set_target), todoset_path(@todoset),
      "après le geste, `parent` EST le todoset d'arrivée — la source doit être retenue avant"
  end

  test "la destination doit être un projet du hub COURANT" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Interdit", kind: "circle", creator: @user)

    patch move_recording_path(@selected_list), params: { target_project_id: elsewhere.id, retour: "todoset" }

    assert_response :not_found
    assert_equal @todoset.id, @selected_list.reload.parent_id, "rien n'a bougé"
    assert_equal @project.id, @selected_list.bucket_id
  end


  # ---------------------------------------------------------------------------
  # #648 — COPIER une LISTE avec ses tâches (VISUAL-SPEC §20, leur « Copy » de
  # menu de liste, en modal). `copy_to_project!` ne convenait pas : il ne sait
  # dupliquer qu'un titre et un corps riche, quand une liste EST son contenu.
  # Chaque tâche passe par `copy_to_list!` — la brique de T-h, pas une seconde
  # version d'elle.

  # Une liste chargée : description, tâches ordonnées, une sous-tâche, des
  # notes, une échéance, un assigné, un commentaire, une accomplie.
  def loaded_list
    @selected_list.recordable.update!(description: "<div>Ce qu'il faut faire avant l'hiver</div>")
    first, second, third = @selected_list.children.where(recordable_type: "Todo").order(:created_at).to_a
    # #649 (revue de pile) — le groupe est une ENTITÉ : « Nord » naît dans la
    # liste et la première tâche s'y re-parente.
    nord = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                              recordable: TodoGroup.new, title: "Nord")
    first.update!(parent: nord)
    first.recordable.update!(notes: "<div>attention au gel</div>", due_on: Date.new(2026, 11, 15),
                                assignee_ids: [ @user.id ])
    Recording.compose!(bucket: @project, creator: @user, parent: first,
                       recordable: Todo.new, title: "Sous-tâche")
    first.comment!(creator: @user, body: "<div>un mot sur la tâche</div>")
    @selected_list.comment!(creator: @user, body: "<div>un mot sur la liste</div>")
    third.recordable.update!(completed: true)
    [ first, second, third ]
  end

  test "le menu d'en-tête porte « Copier », qui ouvre la carte en place" do
    get todoset_path(@todoset, ancienne: 1)

    copy = css_select("[data-testid=todolist-menu-panel]").first.css("[data-testid=todolist-menu-copy]").first
    assert copy, "« Copy » ferme leur premier groupe (§20)"
    assert_equal "a", copy.name, "un lien serveur, comme Modifier"
    assert_equal todoset_path(@todoset, copie_liste: @selected_list.id, anchor: "copie-liste-#{@selected_list.id}", ancienne: 1),
      copy["href"]
  end

  test "« ?copie_liste » ouvre un select de todosets — le projet COURANT compris" do
    other = Project.create!(hub: @hub, name: "Rucher", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    set_elsewhere = other.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    bare = Project.create!(hub: @hub, name: "Tout nu", kind: "circle", creator: @user)
    bare.project_memberships.create!(user: @user)

    get todoset_path(@todoset, copie_liste: @selected_list.id, ancienne: 1)

    form = css_select("[data-testid=todolist-copy-form]").first
    assert form, "la copie s'ouvre en place, sous l'en-tête"
    assert_equal copy_recording_path(@selected_list), form["action"],
      "la MÊME route spine que la copie d'une tâche — étendue, pas doublée"

    select = form.css("select[name=destination_parent_id]").first
    assert select.attributes.key?("required"), "sans choix, le navigateur refuse"
    values = select.css("option").map { |o| o["value"] }.compact.reject(&:empty?)
    assert_includes values, @todoset.id.to_s,
      "la copie OFFRE la destination locale — mesuré en T-h : c'est Move qui l'exclut"
    assert_includes values, set_elsewhere.id.to_s
    assert_not_includes values, bare.id.to_s,
      "un projet sans outil To-dos n'a pas de todoset à offrir — la copie n'équipe pas un projet au passage"

    comments_box = form.css("input[name=include_comments]").first
    assert comments_box, "« Inclure les commentaires » — la différence mesurée avec Move"
    assert_nil comments_box["checked"], "décochée par défaut (précédent T-h)"
    assert_equal "todoset", form.css("input[name=retour]").first&.[]("value")

    # L'en-tête RESTE au-dessus : la carte s'ajoute, elle ne remplace pas.
    assert_equal 1, css_select("h2 a[href='#{todolist_path(@selected_list)}']").size
  end

  test "copier une liste : la copie est PROFONDE, et l'original ne bouge pas" do
    first, _second, third = loaded_list
    other = Project.create!(hub: @hub, name: "Rucher", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    set_elsewhere = other.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording

    assert_difference -> { set_elsewhere.children.where(recordable_type: "Todolist").count }, 1 do
      patch copy_recording_path(@selected_list), params: { destination_parent_id: set_elsewhere.id, retour: "todoset" }
    end
    assert_redirected_to todoset_path(@todoset), "l'original ne bouge pas — on revient là d'où on partait"

    copy = set_elsewhere.children.where(recordable_type: "Todolist").last
    assert_equal @selected_list.title, copy.title
    assert_equal other.id, copy.bucket_id
    assert_includes copy.recordable.description.to_s, "avant l'hiver", "la description suit"

    tasks = copy.children.where(recordable_type: "Todo").order(:position, :created_at)
    assert_equal @selected_list.children.where(recordable_type: "Todo").active.order(:position, :created_at).map(&:title),
      tasks.map(&:title), "les tâches LIBRES suivent, DANS L'ORDRE"
    assert_equal [ other.id ], tasks.map(&:bucket_id).uniq, "la copie vit ENTIÈREMENT dans le projet cible"

    # #649 (revue de pile) — le GROUPE (l'entité) suit avec son titre, et la
    # tâche groupée suit DANS son groupe copié.
    copy_group = copy.children.where(recordable_type: "TodoGroup").find_by(title: "Nord")
    assert copy_group, "le groupe suit — l'entité, pas une chaîne"
    assert_equal other.id, copy_group.bucket_id
    copied = copy_group.children.where(recordable_type: "Todo").find_by(title: first.title)
    assert copied, "la tâche groupée suit, dans son groupe copié"
    assert_equal Date.new(2026, 11, 15), copied.recordable.due_on, "l'échéance suit"
    assert_includes copied.recordable.notes.to_s, "au gel", "les notes suivent"
    assert_equal [ @user.id ], copied.recordable.assignee_ids, "les assignés suivent"
    assert_equal [ "Sous-tâche" ], copied.children.where(recordable_type: "Todo").map(&:title),
      "les sous-tâches suivent"

    assert_not tasks.find { |t| t.title == third.title }.recordable.completed?,
      "l'achèvement ne suit PAS — une copie est du travail neuf (précédent T-h)"
    assert_not copy.recordable.tracked_on_hill?,
      "le suivi Hill Chart ne suit pas : sa position dit où en est CE projet-ci"
    assert_empty copy.comments, "commentaires décochés : ni ceux de la liste…"
    assert_empty copied.comments, "…ni ceux des tâches"
  end

  test "copier une liste dans SON PROPRE todoset, commentaires compris" do
    first, = loaded_list

    patch copy_recording_path(@selected_list), params: { destination_parent_id: @todoset.id,
                                                 include_comments: "1", retour: "todoset" }

    copy = @todoset.children.where(recordable_type: "Todolist").where.not(id: @selected_list.id).sole
    assert_equal @selected_list.title, copy.title
    assert_equal [ "un mot sur la liste" ], copy.comments.map { |c| c.recordable.body.to_plain_text },
      "les commentaires de la LISTE suivent quand on les demande"
    # #649 — la première tâche vit dans le groupe « Nord » : on la retrouve par
    # la traversée, pas par les enfants directs.
    copied = copy.recordable ? Recording.where(recordable_type: "Todo", parent_id: copy.todo_parent_ids).find { |t| t.title == first.title } : nil
    assert copied, "la tâche groupée est là, dans le groupe copié"
    assert_equal [ "un mot sur la tâche" ], copied.comments.map { |c| c.recordable.body.to_plain_text },
      "ceux des TÂCHES aussi"
    assert_equal [ @user.id ], copy.comments.map(&:creator_id),
      "avec leurs AUTEURS d'origine — c'est une copie de la discussion, pas une réécriture"
  end

  test "la copie est INDÉPENDANTE : la modifier ne touche pas l'original" do
    loaded_list

    patch copy_recording_path(@selected_list), params: { destination_parent_id: @todoset.id, retour: "todoset" }
    copy = @todoset.children.where(recordable_type: "Todolist").where.not(id: @selected_list.id).sole

    copy.update!(title: "Titre neuf")
    copied_task = copy.children.where(recordable_type: "Todo").first
    copied_task.recordable.update!(completed: true)
    copied_task.update!(title: "Tâche renommée")

    assert_equal "Préparation du terrain", @selected_list.reload.title
    original = @selected_list.children.where(recordable_type: "Todo").active
    assert_not_includes original.map(&:title), "Tâche renommée"
    assert_equal 0, original.count { |t| t.recordable.completed? && t.title == "Tâche 0" },
      "cocher la copie ne coche pas l'original"
  end

  test "la destination d'une copie de liste doit être un todoset VISIBLE" do
    elsewhere = Project.create!(hub: hubs(:catalunya), name: "Interdit", kind: "circle", creator: @user)
    set_elsewhere = elsewhere.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording

    assert_no_difference -> { Recording.where(recordable_type: "Todolist").count } do
      patch copy_recording_path(@selected_list), params: { destination_parent_id: set_elsewhere.id, retour: "todoset" }
    end
    assert_response :not_found
  end


  # ---------------------------------------------------------------------------
  # T-m — LA PAGE TÂCHE, structure mesurée (VISUAL-SPEC §18, relevé éclair) :
  # leurs sections s'enchaînent article (titre) → field-rows → STEPS (les
  # sous-tâches, à part — PAS une rangée de la grille) → discussion. La
  # géométrie fine n'a pas pu être relevée (bannière de dégradation active
  # chez eux) — seule la STRUCTURE se prend ici.

  test "les sous-tâches de la page tâche sont une SECTION, pas une rangée de champ" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    Recording.compose!(bucket: @project, creator: @user, parent: task,
                       recordable: Todo.new, title: "Étape une")

    get todo_path(task, ancienne: 1)

    section = css_select("[data-testid=todo-subtasks-section]").first
    assert section, "chez eux : section.steps, sous les champs, avant la discussion"
    assert_includes section.text, "Étape une"
    assert_equal 0, section.css("[data-testid=todo-field-row]").size,
      "les sous-tâches ne sont pas une rangée de la grille — leur place est la leur"

    dl = css_select("dl").first
    assert_equal 0, dl.css("[data-testid=todo-subtasks-section]").size,
      "la section vit HORS du dl des champs"

    body = response.body
    assert body.index("todo-subtasks-section") > body.rindex("todo-field-row"),
      "l'ordre mesuré : champs, PUIS sous-tâches"
    assert body.index("todo-subtasks-section") < body.index("recording-comments"),
      "…PUIS la discussion"
  end

  # ---------------------------------------------------------------------------
  # T-h — COPIER une tâche (VISUAL-SPEC §17, « Copy this to-do »). Les deux
  # différences MESURÉES avec Move : la liste COURANTE est offerte (se copier
  # dans sa propre liste est légal), et une case « Include comments », décochée.

  test "« ?copie » ouvre la copie sous la ligne : liste courante OFFERTE, commentaires en option" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first

    get todoset_path(@todoset, copie: task.id, ancienne: 1)

    form = css_select("[data-testid=todo-copy-form]").first
    assert form, "la copie s'ouvre en place, sous la ligne"
    assert_equal copy_recording_path(task), form["action"],
      "la MÊME route spine que la copie des messages — étendue, pas doublée"

    select = form.css("select[name=destination_parent_id]").first
    assert select.attributes.key?("required")
    values = select.css("option").map { |o| o["value"] }.compact.reject(&:empty?)
    assert_includes values, @selected_list.id.to_s,
      "mesuré chez eux : la copie OFFRE la liste courante — c'est Move qui l'exclut"

    comments_box = form.css("input[type=checkbox][name=include_comments]").first
    assert comments_box, "« Include comments », mesuré chez eux"
    assert_nil comments_box["checked"], "décochée par défaut, mesuré chez eux"

    assert_equal "todoset", form.css("input[name=retour]").first&.[]("value")
    assert_equal todoset_path(@todoset, ancienne: 1), form.css("[data-testid=todo-copy-cancel]").first["href"]
  end

  # ---------------------------------------------------------------------------
  # T-g — DÉPLACER une tâche vers une autre liste (VISUAL-SPEC §17). Chez eux :
  # un modal « Move this to-do », deux selects (l'autre PROJET est offert, la
  # liste COURANTE est exclue), submit désactivé sans choix. Chez nous, le geste
  # s'ouvre EN PLACE sous la ligne — le dessin de nos six gestes — avec UN
  # select à optgroups par projet : même service, notre mécanique, écart
  # consigné au registre.

  test "« ?deplacement » ouvre le déplacement sous la ligne : un select par-dessus les projets" do
    other_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                     recordable: Todolist.new, title: "Plantation d'automne")
    other_project = Project.create!(hub: @hub, name: "Rucher", kind: "circle", creator: @user)
    other_project.project_memberships.create!(user: @user)
    set_elsewhere = other_project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    list_elsewhere = Recording.compose!(bucket: other_project, creator: @user, parent: set_elsewhere,
                                        recordable: Todolist.new, title: "Essaims")
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first

    get todoset_path(@todoset, deplacement: task.id, ancienne: 1)

    form = css_select("[data-testid=todo-move-form]").first
    assert form, "le déplacement s'ouvre en place, sous la ligne"
    assert_equal move_recording_path(task), form["action"],
      "la MÊME route spine que le déplacement des messages — étendue, pas doublée"
    assert_equal "patch", form.css("input[name=_method]").first&.[]("value")

    select = form.css("select[name=destination_parent_id]").first
    assert select, "une destination se choisit dans UN select"
    assert select.attributes.key?("required"),
      "sans choix, le navigateur refuse — l'équivalent natif de leur submit désactivé"

    groups = select.css("optgroup").map { |g| g["label"] }
    assert_includes groups, "Verger", "les listes du projet courant, groupées sous son nom"
    assert_includes groups, "Rucher", "chez eux le Move offre les AUTRES projets — le nôtre aussi"

    values = select.css("option").map { |o| o["value"] }.compact.reject(&:empty?)
    assert_includes values, other_list.id.to_s
    assert_includes values, list_elsewhere.id.to_s
    assert_not_includes values, @selected_list.id.to_s,
      "la liste COURANTE est exclue — mesuré chez eux (Move, pas Copy)"

    assert_equal "todoset", form.css("input[name=retour]").first&.[]("value")
    cancel = form.css("[data-testid=todo-move-cancel]").first
    assert_equal todoset_path(@todoset, ancienne: 1), cancel["href"]

    # La ligne d'origine RESTE au-dessus, comme pour l'insertion.
    assert_equal 2, css_select("ul li.group a[href='#{todo_path(task)}']").size
  end

  # ---------------------------------------------------------------------------
  # T-f — INSÉRER UNE TÂCHE (VISUAL-SPEC §17). Chez eux, « Insert a to-do »
  # fait apparaître le formulaire de création juste SOUS la ligne, au milieu de
  # la liste — la tâche naît à CETTE position, pas au pied.

  test "le menu porte « Insérer une tâche », qui ouvre le formulaire sous la ligne" do
    get todoset_path(@todoset, ancienne: 1)
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first
    panel = css_select("[data-testid=todo-line-menu-panel]").first

    insert = panel.css("[data-testid=todo-line-insert]").first
    assert insert, "insérer au milieu est un geste de ligne chez eux"
    assert_equal "a", insert.name, "un lien serveur, comme Modifier"
    assert_equal todoset_path(@todoset, insertion: task.id, anchor: "insertion-#{task.id}", ancienne: 1),
      insert["href"]
  end

  test "« ?insertion » ouvre le formulaire de création SOUS la ligne, qui reste là" do
    task = @selected_list.children.where(recordable_type: "Todo").order(:created_at).first

    get todoset_path(@todoset, insertion: task.id, ancienne: 1)

    form = css_select("[data-testid=todo-insert-form]").first
    assert form, "le formulaire d'insertion se rend"
    assert_equal todolist_todos_path(@selected_list), form["action"],
      "la création passe par la MÊME route — l'insertion n'est qu'une position"
    assert_includes css_select("[data-testid=todo-insert]").first["class"].to_s, "scroll-mt-32",
      "l'ancre doit laisser la ligne d'ORIGINE visible au-dessus du formulaire, pas sous les barres"
    assert_equal task.id.to_s, form.css("input[name=apres]").first&.[]("value"),
      "le champ caché dit APRÈS quelle ligne la tâche naît"
    assert_equal "", form.css("textarea[name='todo[title]']").first.text.strip,
      "une insertion part d'une page blanche — rien à pré-remplir"

    # La ligne d'origine RESTE (contrairement à l'édition, qui la remplace) —
    # et le formulaire vient JUSTE APRÈS elle dans le document.
    body = response.body
    assert_equal 2, css_select("ul li.group a[href='#{todo_path(task)}']").size,
      "la ligne d'origine reste entière, titre et menu"
    assert body.index("todo-insert-form") > body.index(%(href="#{todo_path(task)}")),
      "le formulaire s'insère SOUS la ligne, pas au pied de la liste"

    cancel = form.css("[data-testid=todo-insert-cancel]").first
    assert_equal todoset_path(@todoset, ancienne: 1), cancel["href"],
      "sans JavaScript, Annuler referme en revenant sur l'écran sans le paramètre"
  end
end

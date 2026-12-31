require "test_helper"

# ── #1035 — LES NEUF RETOURS D'USAGE SUR L'OUTIL To-dos (ISC-888→897) ─────────
#
# Michael, le 2026-09-02, captures de Basecamp à l'appui. Deux de ses neuf
# diagnostics étaient à corriger, et le relevé dans le code l'a montré avant
# qu'une ligne ne soit écrite : la plage de dates EXISTAIT (deux champs, deux
# colonnes, un modèle qui la valide — mais rien de visible ne disait laquelle
# était le début), et « Déplacer une liste » EXISTAIT au menu de chaque liste
# (ce qui manquait, c'était le menu de la PAGE).
#
# Les deux points qui portaient le risque sont ici les plus mesurés : la
# diffusion du hill chart, prouvée AU MODÈLE et pas seulement par le formulaire,
# et l'abonnement aux ajouts, prouvé branché sur le mécanisme `Subscription`
# existant plutôt que doublé.
class TodosetFeedback1035Test < ActionDispatch::IntegrationTest
  include ActionCable::TestHelper

  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other_one)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Préparation")
  end

  def hill_stream(set = @set) = Turbo::StreamsChannel.send(:stream_name_from, [ set, :hill ])

  def tache(title, parent: @selected_list)
    Recording.compose!(bucket: @project, creator: @user, parent: parent, recordable: Todo.new, title: title)
  end

  # ══ ISC-889 — LE ••• DE LA PAGE ═════════════════════════════════════════════

  test "l'en-tête porte le ••• partagé avec ses quatre entrées" do
    get todoset_path(@set, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=todoset-menu-notify]", 1
    assert_select "[data-testid=todoset-menu-hill-settings]", 1
    assert_select "[data-testid=todoset-copy-link]", 1
    assert_select "[data-testid=todoset-menu-move]", 1
    # Le ••• est le PARTIAL PARTAGÉ, pas une copie locale : c'est son déclencheur
    # et son panneau qu'on lit ici.
    assert_select "[data-testid=overflow-trigger]", minimum: 1
  end

  test "chaque entrée du ••• mène à son geste" do
    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todoset-menu-hill-settings]" do |nodes|
      assert_equal hill_chart_settings_path(@set), nodes.first["href"]
    end
    assert_select "[data-testid=todoset-copy-link] input[type=hidden]" do |nodes|
      assert_equal todoset_url(@set), nodes.first["value"]
    end
    assert_select "[data-testid=todoset-menu-notify]" do |nodes|
      assert_equal subscriptions_path(recording_id: @set.id), nodes.first.parent["action"]
    end
  end

  # LES DEUX « DÉPLACER », ET COMMENT ILS SE DISTINGUENT À L'ÉCRAN.
  test "le « Déplacer » de la page et celui d'une liste ouvrent deux panneaux distincts" do
    get todoset_path(@set, deplacement_outil: "1", ancienne: 1)
    tool = css_select("[data-testid=todoset-move]").first
    assert tool, "le panneau de l'outil s'ouvre sous le titre de l'écran"
    assert_includes tool.text, I18n.t("ui.deplacer_cet_outil")
    assert_equal 0, css_select("[data-testid=todolist-move]").size, "et pas celui d'une liste"

    get todoset_path(@set, deplacement_liste: @selected_list.id, ancienne: 1)
    list = css_select("[data-testid=todolist-move]").first
    assert list, "le panneau d'une liste s'ouvre sous SON en-tête"
    assert_includes list.text, I18n.t("ui.deplacer_cette_liste")
    assert_equal 0, css_select("[data-testid=todoset-move]").size, "et pas celui de l'outil"

    # Les deux libellés sont réellement différents à l'écran — deux gestes qui
    # se ressembleraient au mot près seraient deux pièges.
    assert_not_equal I18n.t("ui.deplacer_cet_outil"), I18n.t("ui.deplacer_cette_liste")
  end

  test "déplacer l'outil emmène ses listes ET ses tâches libres" do
    tache("Commander le paillage")
    post todoset_todos_path(@set), params: { todo: { title: "Rappeler la pépinière" } }
    target = Project.create!(hub: @hub, name: "Verger", kind: "design", creator: @user)
    target.project_memberships.create!(user: @user)

    patch move_todoset_path(@set), params: { target_project_id: target.id }
    arrival = target.tools.find_by(kind: "todoset").root_recording
    assert_redirected_to todoset_path(arrival)

    assert_equal [ "Préparation" ],
      arrival.children.where(recordable_type: "Todolist").without_loose_todolist.map(&:title)
    assert_equal target.id, @selected_list.reload.bucket_id, "le bucket suit sur toute la descendance"
    assert_equal target.id, Recording.find_by(title: "Commander le paillage").bucket_id
    free = Recording.find_by(title: "Rappeler la pépinière")
    assert_equal arrival.loose_todolist.id, free.reload.parent_id,
      "une tâche libre atterrit dans les tâches libres du projet d'arrivée"
    assert_equal 0, @set.children.where(recordable_type: "Todolist").without_loose_todolist.active.count,
      "l'outil de départ est vidé de ses listes"
  end

  test "seul un outil To-dos se déplace ainsi" do
    assert_raises(ArgumentError) { @selected_list.move_tool_contents_to!(@project, actor: @user) }
  end

  # ══ ISC-889 — L'ÉCRAN DES PARAMÈTRES DU HILL CHART ══════════════════════════

  # « Paramètres du hill chart » (quelles listes sont suivies, avec leur état) est une section de
  # la page React de la colline : la v1 y redirige (`ReactRedirect`), sauf pour une session
  # Academy (écrans React clés par la session), où la page v1 reste servie. C'est dans un projet
  # `academy` que ce test la mesure ; côté React : `api_my_project_hill_chart_test.rb` et
  # `Colline.test.tsx`.
  test "« Paramètres du hill chart » liste les listes et leur état de suivi" do
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    set = session.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    followed = Recording.compose!(bucket: session, creator: @user, parent: set, recordable: Todolist.new, title: "Préparation")
    other = Recording.compose!(bucket: session, creator: @user, parent: set, recordable: Todolist.new, title: "Mise en œuvre")
    followed.recordable.update!(tracked_on_hill: true, hill_position: 40, hill_color: Todolist::HILL_COLORS.first)

    get hill_chart_settings_path(set)
    assert_response :success
    assert_select "h1", text: I18n.t("ui.hill_settings")
    assert_select "[data-testid=hill-settings-row]", 2
    assert_select "[data-testid=hill-settings-untrack]", 1, "la suivie s'y retire"
    assert_select "[data-testid=hill-settings-track]", 1, "l'autre s'y ajoute"
    assert_match other.title, response.body
  end

  test "le suivi demandé depuis l'écran des paramètres pose et retire le suivi, et y revient" do
    post track_on_hill_todolist_path(@selected_list), params: { retour: "reglages" }
    assert_redirected_to hill_chart_settings_path(@set)
    assert @selected_list.recordable.reload.tracked_on_hill?

    delete untrack_on_hill_todolist_path(@selected_list), params: { retour: "reglages" }
    assert_redirected_to hill_chart_settings_path(@set)
    assert_not @selected_list.recordable.reload.tracked_on_hill?
  end

  test "sans le retour, le suivi ramène sur l'écran To-dos comme avant" do
    post track_on_hill_todolist_path(@selected_list)
    assert_redirected_to todoset_path(@set)
  end

  # ══ ISC-890 — L'ABONNEMENT AUX AJOUTS DE TÂCHES ═════════════════════════════

  test "l'abonnement de l'outil est une Subscription, pas un second mécanisme" do
    assert_difference -> { Subscription.count }, 1 do
      post subscriptions_path(recording_id: @set.id)
    end
    subscription = Subscription.order(:created_at).last
    assert_equal @set, subscription.subscribable
    assert_equal @user, subscription.user
    assert @set.subscribed?(@user)

    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todoset-menu-notify][data-state=on]", 1
    assert_match I18n.t("ui.todoset_notify_on"), response.body

    # Le même geste retire — c'est une BASCULE, pas deux routes.
    assert_difference -> { Subscription.count }, -1 do
      post subscriptions_path(recording_id: @set.id)
    end
    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todoset-menu-notify][data-state=off]", 1
  end

  test "une tâche créée dans l'outil prévient l'abonné de l'outil" do
    @set.subscribe!(@other_one)
    assert_difference -> { Notification.where(recipient: @other_one, kind: "todo_added").count }, 1 do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Commander le paillage" } }
    end
    # La notification pointe la LISTE où la tâche a atterri — la destination utile,
    # et déjà celle des abonnés de liste : l'abonnement de l'outil se branche sur
    # le même envoi (`notify_container_subscribers`), il n'en fabrique pas un
    # second qui pointerait ailleurs.
    notif = Notification.where(recipient: @other_one, kind: "todo_added").last
    assert_equal @selected_list, notif.recording
  end

  test "une tâche libre prévient aussi l'abonné de l'outil" do
    @set.subscribe!(@other_one)
    assert_difference -> { Notification.where(recipient: @other_one, kind: "todo_added").count }, 1 do
      post todoset_todos_path(@set), params: { todo: { title: "Rappeler la pépinière" } }
    end
  end

  test "se désabonner rend le silence" do
    @set.subscribe!(@other_one)
    @set.subscriptions.where(user: @other_one).destroy_all
    assert_no_difference -> { Notification.where(recipient: @other_one, kind: "todo_added").count } do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Une autre" } }
    end
  end

  test "une SOUS-tâche ne fait pas sonner l'abonnement de l'outil" do
    bearer = tache("Commander le paillage")
    @set.subscribe!(@other_one)
    assert_no_difference -> { Notification.where(recipient: @other_one, kind: "todo_added").count } do
      Recording.compose!(bucket: @project, creator: @user, parent: bearer,
                         recordable: Todo.new, title: "Appeler le fournisseur")
    end
  end

  test "l'abonné d'une LISTE n'est pas prévenu deux fois" do
    @selected_list.subscribe!(@other_one)
    @set.subscribe!(@other_one)
    assert_difference -> { Notification.where(recipient: @other_one, kind: "todo_added").count }, 1 do
      post todolist_todos_path(@selected_list), params: { todo: { title: "Commander le paillage" } }
    end
  end

  # ══ ISC-891 — LA COURBE S'ÉTALE ═════════════════════════════════════════════

  test "la colline s'étire sur toute la largeur, et son axe aussi" do
    @selected_list.recordable.update!(tracked_on_hill: true, hill_position: 40,
                              hill_color: Todolist::HILL_COLORS.first)
    get todoset_path(@set, ancienne: 1)

    svg = css_select("[data-testid=hill-chart] svg").first
    assert svg, "la colline se rend"
    assert_equal "none", svg["preserveAspectRatio"],
      "sans quoi le viewBox se centre et laisse deux marges vides (le défaut relevé)"
    assert_includes svg["class"].to_s, "w-full"

    axis = svg.css("line").find { |l| l["x1"] == "0" && l["x2"] == "100" }
    assert axis, "le trait d'axe court d'un bord à l'autre"

    curve = svg.css("[data-testid=hill-curve]").first
    assert curve, "la courbe est une polyline du viewBox 0..100"
    xs = curve["points"].split(" ").map { |p| p.split(",").first.to_i }
    assert_equal 0, xs.min
    assert_equal 100, xs.max
    assert_equal "non-scaling-stroke", curve["vector-effect"],
      "le trait garde son épaisseur malgré l'étirement"
  end

  test "un point est un élément HTML posé en pourcentage, avec son étiquette reliée" do
    @selected_list.recordable.update!(tracked_on_hill: true, hill_position: 40,
                              hill_color: Todolist::HILL_COLORS.first)
    get todoset_path(@set, ancienne: 1)

    point = css_select("[data-testid=hill-dot]").first
    assert point, "un point par liste suivie"
    assert_equal "40", point["data-position"]
    assert_includes point["style"], "left: 40%"
    assert_includes point["class"], "rounded-full", "un disque rond, pas une ellipse étirée"

    label = css_select("[data-testid=hill-dot-label]").first
    assert label, "le point porte son étiquette"
    assert_includes label.text, @selected_list.title
    assert_includes label["style"], "left: 40%"
  end

  test "la colline n'a plus qu'un rendu, partagé par le tableau de bord et le composer" do
    @selected_list.recordable.update!(tracked_on_hill: true, hill_position: 40)
    get hill_chart_composer_path(@set, ancienne: 1)
    assert_response :success
    svg = css_select("svg").find { |n| n["preserveAspectRatio"] == "none" }
    assert svg, "le composer rend la MÊME colline (partiel partagé), pas une copie"
    assert_select "[data-hill-chart-target=dot]", 1
  end

  # ══ ISC-892 — LA DIFFUSION, POSÉE AU MODÈLE ═════════════════════════════════

  test "déplacer un point diffuse — depuis le MODÈLE, sans contrôleur" do
    @selected_list.recordable.update!(tracked_on_hill: true, hill_position: 20,
                              hill_color: Todolist::HILL_COLORS.first)
    assert_broadcasts hill_stream, 1 do
      @selected_list.recordable.update!(hill_position: 72)
    end
  end

  test "la diffusion part aussi quand c'est le formulaire qui écrit" do
    post track_on_hill_todolist_path(@selected_list)
    assert_broadcasts hill_stream, 2 do
      # Une pour la position, une pour l'instantané : le bloc porte les deux
      # (le point ET « Mis à jour il y a… » avec son pager).
      post hill_chart_updates_path(@set), params: { positions: { @selected_list.id.to_s => "72" }, notify: "none" }
    end
    assert_equal 72, @selected_list.recordable.reload.hill_position
  end

  test "suivre une liste diffuse, la retirer aussi" do
    assert_broadcasts hill_stream, 1 do
      @selected_list.recordable.update!(tracked_on_hill: true, hill_position: 15)
    end
    assert_broadcasts hill_stream, 1 do
      @selected_list.recordable.update!(tracked_on_hill: false)
    end
  end

  test "créer une liste ORDINAIRE ne diffuse rien" do
    assert_no_broadcasts hill_stream do
      Recording.compose!(bucket: @project, creator: @user, parent: @set,
                         recordable: Todolist.new, title: "Sans colline")
    end
  end

  test "la page s'abonne au flux, et le conteneur de diffusion existe même vide" do
    get todoset_path(@set, ancienne: 1)
    assert_select "turbo-cable-stream-source", 1..99
    assert_match ActionView::RecordIdentifier.dom_id(@set, :hill), response.body,
      "sans ce conteneur, suivre une PREMIÈRE liste n'aurait rien à remplacer"
  end

  # ══ ISC-894 — LES PERSONNES, AU SÉLECTEUR PARTAGÉ ═══════════════════════════

  test "« Assigner à » et « Quand c'est fait » rendent le sélecteur partagé" do
    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    form = css_select("[data-testid=todo-add-form]").first

    assert_equal 1, form.css("[data-testid=todo-add-assignee-field]").size,
      "c'est shared/_people_field — pas une copie"
    assert_equal 1, form.css("[data-testid=todo-add-watcher-field]").size
    # Le catalogue de candidats du composant, avec avatar et e-mail.
    source = form.css("[data-testid=todo-add-assignee-field] template div[data-id]").first
    assert source, "les candidats voyagent dans le catalogue du composant"
    assert source["data-initial"].present?, "avec leur initiale d'avatar"
    assert source["data-color"].present?, "et leur couleur de pastille"
    # Et le champ caché vide reste : c'est lui qui permet de TOUT retirer.
    assert form.css("input[type=hidden][name='todo[assignee_ids][]'][value='']").any?
  end

  test "les ids du sélecteur ne se répètent pas d'une liste à l'autre" do
    Recording.compose!(bucket: @project, creator: @user, parent: @set,
                       recordable: Todolist.new, title: "Mise en œuvre")
    get todoset_path(@set, ancienne: 1)
    ids = css_select("[data-testid$=-assignee-field] input[role=combobox]").map { |n| n["id"] }
    assert_equal ids.size, ids.uniq.size, "deux formulaires d'ajout, deux ids distincts"
    assert_operator ids.size, :>=, 2
  end

  test "assigner par le sélecteur produit exactement le même résultat qu'avant" do
    post todolist_todos_path(@selected_list), params: {
      todo: { title: "Commander le paillage", assignee_ids: [ "", @other_one.id.to_s ] }
    }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_includes todo.recordable.assignees, @other_one
  end

  # ══ ISC-895 — L'ÉCHÉANCE ═══════════════════════════════════════════════════
  # La plage de dates est retirée (2026-10-27, todos_single_due_date_test).

  test "une seule date, et « Répéter » continue de s'accrocher à l'échéance" do
    post todolist_todos_path(@selected_list), params: { todo: { title: "Une seule date", due_on: "2026-09-10" } }
    todo = Recording.where(recordable_type: "Todo").order(:created_at).last
    assert_equal Date.new(2026, 9, 10), todo.recordable.due_on
    assert_nil todo.recordable.starts_on

    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    row = css_select("[data-testid=todo-add-repeat-row]").first
    assert row, "la rangée « Répéter » est servie"
    assert row.attributes.key?("hidden"), "masquée tant qu'aucune date n'est choisie"
    assert_equal 1, css_select("[data-testid=todo-add-due][data-repeat-row-target=date]").size,
      "et c'est bien l'échéance qui la réveille"
  end

  # ══ ISC-896 — NOTES ET SOUS-TÂCHES ══════════════════════════════════════════

  test "notes et sous-tâches sont REPLIÉES sur une tâche neuve" do
    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    assert_select "details[data-testid=todo-add-notes-fold]:not([open])", 1
    assert_select "details[data-testid=todo-add-subtasks-fold]:not([open])", 1
    assert_select "[data-testid=todo-add-notes-trigger]", text: I18n.t("ui.ajouter_details_fichier")
    assert_select "[data-testid=todo-add-subtasks-trigger]", text: I18n.t("ui.ajouter_sous_taches")
  end

  test "une tâche qui PORTE des notes les montre dépliées" do
    todo = tache("Commander le paillage")
    todo.recordable.update!(notes: "<div>Chez Semisto, pas ailleurs.</div>")
    get todoset_path(@set, edition: todo.id, ancienne: 1)
    assert_select "details[data-testid=todo-edit-notes-fold][open]", 1,
      "replier ce qui existe reviendrait à le cacher"
  end

  test "une tâche qui PORTE des sous-tâches les montre dépliées" do
    todo = tache("Commander le paillage")
    Recording.compose!(bucket: @project, creator: @user, parent: todo,
                       recordable: Todo.new, title: "Appeler le fournisseur")
    get todoset_path(@set, edition: todo.id, ancienne: 1)
    assert_select "details[data-testid=todo-edit-subtasks-fold][open]", 1
    assert_select "[data-testid=todo-edit-subtask-existing]", 1
  end

  test "le formulaire de sous-tâche porte intitulé, assignation, échéance et ses deux boutons" do
    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    form = css_select("[data-testid=todo-add-form]").first
    assert form.css("input[name='todo[subtask_titles][]']").any?
    assert form.css("select[name='todo[subtask_assignee_ids][]']").any?
    assert form.css("input[name='todo[subtask_due_ons][]']").any?
    assert_equal 1, form.css("[data-testid=todo-add-subtask-add]").size
    assert_equal 1, form.css("[data-testid=todo-add-subtask-cancel]").size
  end

  test "une sous-tâche naît avec sa personne et sa date" do
    post todolist_todos_path(@selected_list), params: { todo: {
      title: "Commander le paillage",
      subtask_titles: [ "Appeler le fournisseur", "" ],
      subtask_assignee_ids: [ @other_one.id.to_s, "" ],
      subtask_due_ons: [ "2026-09-12", "" ]
    } }
    parent = Recording.find_by(title: "Commander le paillage")
    under = parent.children.where(recordable_type: "Todo").first
    assert under, "la sous-tâche est bien composée"
    assert_equal Date.new(2026, 9, 12), under.recordable.due_on
    assert_includes under.recordable.assignees, @other_one
  end

  test "une ligne vide au milieu ne décale ni la personne ni la date" do
    post todolist_todos_path(@selected_list), params: { todo: {
      title: "Chantier",
      subtask_titles: [ "", "Creuser", "Pailler" ],
      subtask_assignee_ids: [ @user.id.to_s, "", @other_one.id.to_s ],
      subtask_due_ons: [ "2026-09-01", "", "2026-09-20" ]
    } }
    parent = Recording.find_by(title: "Chantier")
    under = parent.children.where(recordable_type: "Todo").order(:position).to_a
    assert_equal %w[Creuser Pailler], under.map(&:title)
    assert_empty under.first.recordable.assignees, "la ligne vide n'a rien légué à Creuser"
    assert_nil under.first.recordable.due_on
    assert_includes under.second.recordable.assignees, @other_one
    assert_equal Date.new(2026, 9, 20), under.second.recordable.due_on
  end

  # ══ ISC-897 — CRÉER UNE LISTE ═══════════════════════════════════════════════

  test "le formulaire de création reprend celui de Basecamp" do
    get todoset_path(@set, ancienne: 1)
    assert_select "[data-testid=todolist-new-title][placeholder=?]", I18n.t("ui.todolist_name_placeholder")
    assert_select "[data-testid=todolist-description]", 1
    assert_select "[data-testid=todolist-track-on-create]", 1
    assert_select "[data-testid=todolist-new-submit]", 1
    assert_select "[data-testid=todolist-new-cancel]", 1
    assert_match I18n.t("ui.todolist_track_on_create"), response.body
  end

  test "« Utiliser un modèle… » a quitté l'en-tête pour le formulaire" do
    get todoset_path(@set, ancienne: 1)
    link = css_select("[data-testid=todoset-use-template]").first
    assert link, "le testid est conservé — c'est le même lien qui change de place"
    assert_equal new_todoset_template_copy_path(@set), link["href"]
    # Il vit DANS le panneau de création, à côté des boutons — pas dans l'en-tête.
    panel = css_select("[data-disclosure-target=panel]").first
    assert panel
    assert_equal 1, panel.css("[data-testid=todoset-use-template]").size
    header = css_select("h1").first.parent
    assert_equal 0, header.css("[data-testid=todoset-use-template]").size
  end

  test "la case de suivi écrit tracked_on_hill à la création" do
    post todoset_todolists_path(@set), params: {
      todolist: { title: "Sur la colline", track_on_hill: "1" }
    }
    list = Recording.find_by(title: "Sur la colline")
    assert list.recordable.tracked_on_hill?
    assert list.recordable.hill_color.present?
  end
end

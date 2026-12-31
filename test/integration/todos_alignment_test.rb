require "test_helper"

# #882 — trois finitions, trois gardes.
#
# A — les carrés blancs autour des avatars de « Qui participe ». La cause n'est
#     ni un style de survol hérité ni la couche de repli d'`avatar_controller` :
#     le span portait `ring-2 ring-white` SANS arrondi, et un `ring` Tailwind
#     suit le rayon de bordure de son élément. L'anneau était donc carré. Il
#     l'était depuis toujours — blanc sur blanc, invisible ; le lien parent
#     porte `hover:bg-loam-100`, et au survol le fond fonce.
#
# B — l'alignement. La colonne de gauche d'une ligne vaut
#     [case de sélection 14px][gap 8px][case à cocher 20px]. Le formulaire
#     d'ajout, les lignes ACCOMPLIES et les SÉRIES ne rendent pas la case de
#     sélection : leur case remontait de 22 px. Le décalage ne concernait donc
#     pas que le formulaire — il existait entre les lignes elles-mêmes.
#
# C — le bloc des tâches libres ne disait rien de lui-même.
class TodosAlignmentTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    @projet = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle",
                              access: "all_access", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @projet, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Semis")
    @active = Recording.compose!(bucket: @projet, creator: @user, parent: @selected_list,
                                 recordable: Todo.new, title: "Trier les graines")
    @done = Recording.compose!(bucket: @projet, creator: @user, parent: @selected_list,
                                recordable: Todo.new, title: "Commander le terreau")
    @done.recordable.complete!(by: @user)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  # ── A ──────────────────────────────────────────────────────────────────────
  test "l'anneau blanc des avatars est ROND, pas carré" do
    get project_path(@projet, ancienne: 1)
    assert_response :success

    rings = css_select("[data-testid=pt-member-avatar]")
    assert_operator rings.size, :>=, 1, "l'en-tête doit porter au moins un avatar"
    rings.each do |a|
      classes = a["class"].to_s
      assert_includes classes, "ring-2", "l'anneau reste — ce n'est pas lui le défaut"
      assert_includes classes, "rounded-full",
        "un `ring` suit le rayon de bordure : sans arrondi, l'anneau blanc est un CARRÉ"
    end
  end

  # ── B ──────────────────────────────────────────────────────────────────────
  test "le formulaire d'ajout réserve la gouttière de sélection" do
    get todoset_path(@todoset, nouvelle_tache: @selected_list.id, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=todo-add-form] [data-testid=todo-select-gutter]", 1,
      "sans ce vide, la case du formulaire remonte de 22 px vers la gauche"
  end

  test "une tâche ACCOMPLIE retombe dans la même colonne qu'une tâche active" do
    # Le décalage ne concernait pas que le formulaire : il existait ENTRE les
    # lignes. Une accomplie ne rend pas la case de sélection.
    get todoset_path(@todoset, completed: [ @selected_list.id ], ancienne: 1)
    assert_response :success
    # `{ minimum: 1 }` accolé : sans les accolades, Ruby lit un hash suivi
    # d'une chaîne orpheline et refuse le fichier. Piège déjà rencontré.
    assert_select "[data-testid=todo-select-gutter]", { minimum: 1 },
      "une ligne sans case de sélection doit réserver sa place"
  end

  # ── C ──────────────────────────────────────────────────────────────────────
  # ── ISC-893 (2026-09-02) — LE GESTE DE BASECAMP, ET RIEN D'AUTRE ───────────
  # Ce banc prouvait le bandeau de #882 C (titre « Tâches libres », phrase
  # d'aide, seconde phrase sous le champ). Michael a demandé le geste de
  # Basecamp à la place : une case vide suivie d'un lien « Ajouter une tâche »,
  # qui déplie le champ au clic. Le banc suit la demande, et garde ce qui
  # comptait — que le geste soit REPLIÉ au départ, et que le champ soit là.
  test "les tâches libres s'ajoutent par une case vide et un lien, replié au départ" do
    get todoset_path(@todoset, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=loose-todos-header]", 0, "le bandeau de chrome a disparu"
    assert_select "[data-testid=loose-todo-hint]", 0
    assert_select "details[data-testid=loose-todo-add]:not([open])", 1,
      "le champ est REPLIÉ tant qu'on n'a pas cliqué"
    trigger = css_select("[data-testid=loose-todo-trigger]").first
    assert trigger, "le déclencheur est une case vide suivie d'un lien"
    assert_equal 1, trigger.css("[data-testid=loose-todo-box]").size, "la case à cocher vide"
    assert_includes trigger.text, I18n.t("ui.ajouter_une_tache")
    # Le champ reste servi (le repli est natif, donc utilisable sans JavaScript).
    assert_select "[data-testid=loose-todo-form] [data-testid=loose-todo-input]", 1
  end

  test "revenir d'un jet en rafale rouvre le champ" do
    get todoset_path(@todoset, tache_libre: 1, ancienne: 1)
    assert_select "details[data-testid=loose-todo-add][open]", 1,
      "après une création, le champ se rouvre pour la suivante"
  end

  test "jeter une tâche libre produit exactement le même résultat qu'avant" do
    # La garde fonctionnelle : la refonte ne change RIEN au comportement.
    # `Todo.count` et non `Recording.count` : la PREMIÈRE tâche libre d'un
    # todoset crée AUSSI la todolist système qui les héberge (`todolists.loose`,
    # créée paresseusement). Compter les recordings donnerait +2 la première
    # fois et +1 ensuite — un test qui dépendrait de l'ordre d'exécution.
    assert_difference "Todo.count", 1 do
      post todoset_todos_path(@todoset), params: { todo: { title: "Rappeler la pépinière" } }
    end
    created = Recording.find_by(title: "Rappeler la pépinière")
    assert created, "la tâche doit exister"
    assert_equal @projet.id, created.bucket_id
    refute_equal @selected_list.id, created.parent_id, "une tâche libre n'entre pas dans une liste ordinaire"
  end
end

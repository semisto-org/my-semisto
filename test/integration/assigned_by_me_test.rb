require "test_helper"

# « Stuff I've assigned » — leur second onglet sur « My tasks », relevé le
# 2026-08-02. Leur état vide donne la définition exacte :
#
#   « Nothing assigned yet — To-dos and cards that you assign to others will
#     show up here. »
#
# Deux mots portent tout le travail. « YOU assign » : nos deux tables de
# jointure ne gardaient que celui qui REÇOIT, jamais celui qui confie — il a
# fallu l'ajouter. « to OTHERS » : se donner une tâche à soi-même, c'est la
# prendre, pas la confier.
class AssignedByMeTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @project.project_memberships.create!(user: @other_one)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
  end

  test "ce que j'ai confié à quelqu'un d'autre apparaît" do
    entrust("Tailler les pommiers", @other_one)

    get my_assigned_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=assigned-task]", 1
    assert_select "[data-testid=assigned-person]", text: @other_one.display_name
  end

  # « to OTHERS ».
  test "une tâche que je me suis donnée n'est pas une tâche confiée" do
    entrust("La mienne", @user)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0
    assert_select "[data-testid=assigned-blank]", 1
  end

  # « YOU assign ». Sans la colonne, l'écran montrerait tout ce que le projet a
  # assigné à qui que ce soit.
  test "ce qu'un autre a confié ne m'appartient pas" do
    task = Recording.compose!(bucket: @project, creator: @other_one, parent: @selected_list,
                               recordable: Todo.new, title: "La sienne")
    Current.set(user: @other_one) { task.recordable.assignees << @user }

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0
  end

  # La règle vit sur le modèle : `assignee_ids=` construit la jointure sans
  # passer par un contrôleur, et six chemins l'utilisent.
  test "assigner par le formulaire enregistre qui a confié" do
    post todolist_todos_path(@selected_list), params: { todo: { title: "Par l'écran", assignee_ids: [ @other_one.id ] } }

    row = TodoAssignment.last
    assert_equal @user, row.assigner, "aucun contrôleur ne pose cette valeur — c'est le modèle"
    assert_equal @other_one, row.user
  end

  test "une carte confiée y figure comme une tâche" do
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    # Le tableau naît AVEC son Triage (`Project#add_tool`) : en composer un second
    # posait une colonne système en double, ce que la spine refuse depuis ISC-121.
    column = triage_of(table)
    card = Recording.compose!(bucket: @project, creator: @user, parent: column,
                               recordable: Card.new, title: "Commander le grillage")
    card.recordable.assignees << @other_one

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task][data-kind=card]", 1
  end

  test "une tâche terminée sort de l'écran" do
    task = entrust("Faite", @other_one)
    task.recordable.complete!(by: @other_one)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0
  end

  # Le bornage, comme partout : l'écran ne survit pas à la perte d'accès.
  test "quitter un projet fait disparaître ce qu'on y avait confié" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: @user)
    closed.project_memberships.create!(user: @other_one)
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    task = Recording.compose!(bucket: closed, creator: @user, parent: todoset,
                               recordable: Todo.new, title: "Dans le cercle fermé")
    task.recordable.assignees << @other_one
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0,
      "on garderait un titre qu'on n'a plus le droit de lire"
  end

  # Le groupe vient de la LIGNE D'ASSIGNATION, pas de `assignees.first`. Une
  # tâche confiée à deux personnes est attendue de deux personnes : elle doit
  # figurer sous chacune. Prendre le premier assigné en perdrait une, et je ne
  # relancerais jamais celle-là.
  test "une tâche confiée à deux personnes figure sous chacune" do
    third = User.create!(full_name: "Troisième", email_address: "troisieme@semisto.test", password: "motdepasse")
    Membership.create!(user: third, hub: @hub, role: "member")
    @project.project_memberships.create!(user: third)

    task = entrust("Deux mains", @other_one)
    Current.set(user: @user) { task.recordable.assignees << third }

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-group]", 2
    assert_select "[data-testid=assigned-task]", 2
    assert_select "[data-testid=assigned-person]", text: @other_one.display_name
    assert_select "[data-testid=assigned-person]", text: third.display_name
  end

  # Et l'inverse : une personne ajoutée par quelqu'un d'autre sur MA tâche n'est
  # pas quelqu'un à qui j'ai confié quoi que ce soit.
  test "une personne ajoutée par un autre ne devient pas mon groupe" do
    third = User.create!(full_name: "Troisième", email_address: "troisieme@semisto.test", password: "motdepasse")
    Membership.create!(user: third, hub: @hub, role: "member")
    @project.project_memberships.create!(user: third)

    task = entrust("Deux mains", @other_one)
    Current.set(user: users(:two)) { task.recordable.assignees << third }

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-group]", 1
    assert_select "[data-testid=assigned-person]", text: third.display_name, count: 0
  end

  # Un onglet qui n'existe que d'un côté est un cul-de-sac.
  test "les deux écrans portent les deux onglets" do
    get my_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-tasks-tab-assigned]", 1
    assert_select "[data-testid=my-tasks-tab-mine][aria-current=page]", 1

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=my-tasks-tab-mine]", 1
    assert_select "[data-testid=my-tasks-tab-assigned][aria-current=page]", 1
  end

  # ── #1032 (ISC-881) — l'écran dit ce qu'il montre, et montre ce qui est fait ──
  #
  # Michael, 2026-09-02 : « je suppose que ça n'affiche que des tâches non
  # réalisées, mais je ne sais pas ». Sa supposition était exacte, et c'était le
  # défaut : le `reject` filtrait EN SILENCE.

  test "les deux surfaces annoncent qu'elles listent ce qui reste à faire" do
    entrust("Tailler les pommiers", @other_one)

    two_surfaces do |path|
      assert_select "[data-testid=assigned-scope]", { text: I18n.t("ui.my_assigned_scope"), count: 1 },
        "#{path} : un filtre muet fait douter de tout ce que l'écran montre"
    end
  end

  test "le dépliant des terminées est replié par défaut" do
    entrust("Faite", @other_one).recordable.complete!(by: @other_one)

    two_surfaces do |path|
      assert_select "[data-testid=assigned-completed]", 0, path
      assert_select "[data-testid=assigned-show-completed]", 1, path
    end
  end

  test "déplié, il rend les terminées avec leur date d'achèvement et la personne" do
    entrust("Faite", @other_one).recordable.complete!(by: @other_one)

    two_surfaces(completed: "1") do |path|
      assert_select "[data-testid=assigned-completed] [data-testid=assigned-task-completed]", 1, path
      assert_select "[data-testid=assigned-task-completed-at]", 1,
        "#{path} : « c'est fait » sans « quand » ne répond qu'à la moitié de la question"
      assert_select "[data-testid=assigned-completed-person]", { text: @other_one.display_name }, path
      assert_select "[data-testid=assigned-hide-completed]", 1, path
    end
  end

  # Le dépliant est offert MÊME quand rien n'est en attente : c'est justement là
  # qu'on veut voir ce qui a été fait, et un état vide qui dirait « rien de
  # confié » mentirait.
  test "rien en attente laisse quand même la porte des terminées" do
    entrust("Faite", @other_one).recordable.complete!(by: @other_one)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-blank]", 1
    assert_select "[data-testid=assigned-show-completed]", 1
  end

  # Même bornage que le reste de l'écran : la liste des terminées ne survit pas
  # à la perte d'accès non plus.
  test "quitter un projet fait disparaître ce qu'on y avait confié ET terminé" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: @user)
    closed.project_memberships.create!(user: @other_one)
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    task = Recording.compose!(bucket: closed, creator: @user, parent: todoset,
                               recordable: Todo.new, title: "Dans le cercle fermé")
    Current.set(user: @user) { task.recordable.assignees << @other_one }
    task.recordable.complete!(by: @other_one)
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get my_assigned_tasks_path(ancienne: 1, completed: "1")
    assert_select "[data-testid=assigned-task-completed]", 0,
      "on garderait un titre qu'on n'a plus le droit de lire"
    assert_select "[data-testid=assigned-completed-blank]", 1
  end

  # Le filtre de vue porte aussi sur le dépliant : sinon la frappe réduirait la
  # liste du haut et laisserait celle du bas intacte.
  test "le filtre porte aussi sur les terminées" do
    entrust("Tailler les pommiers", @other_one).recordable.complete!(by: @other_one)
    entrust("Commander le grillage", @other_one).recordable.complete!(by: @other_one)

    get my_assigned_tasks_path(ancienne: 1, completed: "1", q: "pommiers")
    assert_select "[data-testid=assigned-task-completed]", 1
  end

  # ── #1032 (ISC-882) — chaque ligne situe la tâche ────────────────────────────

  test "la ligne porte le nom de sa liste, à côté du projet" do
    entrust("Tailler les pommiers", @other_one)

    two_surfaces do |path|
      assert_select "[data-testid=assigned-task-place]", { text: "Chantier", count: 1 }, path
      assert_select "[data-testid=assigned-task-project]", { text: @project.name, count: 1 }, path
    end
  end

  # Une tâche GROUPÉE porte le nom de sa LISTE, pas celui de son groupe : c'est
  # la liste qui situe (Todolist > TodoGroup > Todo — deux crans à remonter).
  test "une tâche groupée porte le nom de sa liste" do
    group = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: TodoGroup.new, title: "Semis d'automne")
    entrust("Semer les fèves", @other_one, parent: group)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task-place]", text: "Chantier"
  end

  test "une tâche hors liste n'affiche ni libellé creux ni séparateur orphelin" do
    entrust("Sans liste", @other_one, parent: @todoset)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 1
    assert_select "[data-testid=assigned-task-place]", 0
  end

  # L'arbitrage de #1032 : la carte porte son TABLEAU, pas sa colonne. Ce champ
  # répond à « où est-ce » ; la colonne est un état qui bouge, et l'état a
  # maintenant sa réponse propre avec le dépliant des terminées.
  test "une carte porte le nom de son tableau" do
    card("Commander le grillage", @other_one)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task][data-kind=card]", 1
    assert_select "[data-testid=assigned-task-place]", text: "Chantiers"
  end

  # ISC-882 — LE GARDE-FOU. Le lieu se lit sur des parents PRÉCHARGÉS : sans ce
  # test, l'écran gagnerait une requête PAR LIGNE le jour où quelqu'un touchera
  # au préchargement sans le savoir.
  #
  # On mesure DEUX FOIS LE MÊME DÉCOR, une fois deux fois plus fourni : mêmes
  # formes (tâche en liste, tâche groupée deux crans plus bas, tâche d'une autre
  # liste, carte), même projet, même personne. Un préchargement coûte une requête
  # par TYPE et par ÉTAGE — jamais par ligne : doubler les lignes sans rien
  # changer d'autre doit donc rendre exactement le même compte. Ajouter une forme
  # ou un projet ferait bouger le compte pour une raison qui n'est pas celle
  # qu'on surveille.
  test "afficher le lieu ne coûte aucune requête par ligne" do
    entrusted_setup("Une")
    get my_assigned_tasks_path(ancienne: 1) # chauffe les caches de schéma
    small = count_queries { get my_assigned_tasks_path(ancienne: 1) }
    assert_select "[data-testid=assigned-task]", 4

    entrusted_setup("Deux")
    large = count_queries { get my_assigned_tasks_path(ancienne: 1) }
    assert_select "[data-testid=assigned-task]", 8

    assert_equal small, large,
      "le lieu doit se lire sur les parents préchargés — pas une requête de plus par ligne"
  end

  private

  def two_surfaces(**params)
    [ my_assigned_tasks_path(ancienne: 1, **params), my_tasks_popup_path(tab: "assigned", **params) ].each do |path|
      get path
      assert_response :success, path
      yield path
    end
  end

  # Les quatre formes de ligne de cet écran, confiées à la même personne dans le
  # même projet : en liste, groupée (deux crans sous sa liste), dans une seconde
  # liste, et en carte.
  def entrusted_setup(suffix)
    @other_list ||= Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                        recordable: Todolist.new, title: "Verger haut")
    @group ||= Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                   recordable: TodoGroup.new, title: "Semis d'automne")
    entrust("En liste #{suffix}", @other_one)
    entrust("Groupée #{suffix}", @other_one, parent: @group)
    entrust("Autre liste #{suffix}", @other_one, parent: @other_list)
    card("Carte #{suffix}", @other_one)
  end

  def count_queries
    n = 0
    probe = ->(_, _, _, _, charge) { n += 1 unless charge[:name].to_s.in?(%w[SCHEMA TRANSACTION CACHE]) }
    ActiveSupport::Notifications.subscribed(probe, "sql.active_record") { yield }
    n
  end

  def entrust(title, person, due_on: nil, parent: nil)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: parent || @selected_list,
                                   recordable: Todo.new(due_on: due_on), title: title)
    Current.set(user: @user) { recording.recordable.assignees << person }
    recording
  end

  def card(title, person)
    @table ||= @project.install_tool!(kind: "card_table", name: "Chantiers", creator: @user).root_recording
    @column ||= triage_of(@table)
    recording = Recording.compose!(bucket: @project, creator: @user, parent: @column,
                                   recordable: Card.new, title: title)
    Current.set(user: @user) { recording.recordable.assignees << person }
    recording
  end

  # Le Triage posé par l'installation de l'outil — il n'y en a qu'un (ISC-121).
  def triage_of(table)
    table.children.where(recordable_type: "CardColumn").includes(:recordable)
           .detect { |c| c.recordable.triage? }
  end
end

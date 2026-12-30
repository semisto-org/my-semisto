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
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @projet.project_memberships.create!(user: @autre)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @projet, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Chantier")
  end

  test "ce que j'ai confié à quelqu'un d'autre apparaît" do
    confier("Tailler les pommiers", @autre)

    get my_assigned_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=assigned-task]", 1
    assert_select "[data-testid=assigned-person]", text: @autre.display_name
  end

  # « to OTHERS ».
  test "une tâche que je me suis donnée n'est pas une tâche confiée" do
    confier("La mienne", @user)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0
    assert_select "[data-testid=assigned-blank]", 1
  end

  # « YOU assign ». Sans la colonne, l'écran montrerait tout ce que le projet a
  # assigné à qui que ce soit.
  test "ce qu'un autre a confié ne m'appartient pas" do
    task = Recording.compose!(bucket: @projet, creator: @autre, parent: @liste,
                               recordable: Todo.new, title: "La sienne")
    Current.set(user: @autre) { task.recordable.assignees << @user }

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0
  end

  # La règle vit sur le modèle : `assignee_ids=` construit la jointure sans
  # passer par un contrôleur, et six chemins l'utilisent.
  test "assigner par le formulaire enregistre qui a confié" do
    post todolist_todos_path(@liste), params: { todo: { title: "Par l'écran", assignee_ids: [ @autre.id ] } }

    row = TodoAssignment.last
    assert_equal @user, row.assigner, "aucun contrôleur ne pose cette valeur — c'est le modèle"
    assert_equal @autre, row.user
  end

  test "une carte confiée y figure comme une tâche" do
    table = @projet.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    # Le tableau naît AVEC son Triage (`Project#add_tool`) : en composer un second
    # posait une colonne système en double, ce que la spine refuse depuis ISC-121.
    column = triage_de(table)
    card = Recording.compose!(bucket: @projet, creator: @user, parent: column,
                               recordable: Card.new, title: "Commander le grillage")
    card.recordable.assignees << @autre

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task][data-kind=card]", 1
  end

  test "une tâche terminée sort de l'écran" do
    task = confier("Faite", @autre)
    task.recordable.complete!(by: @autre)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 0
  end

  # Le bornage, comme partout : l'écran ne survit pas à la perte d'accès.
  test "quitter un projet fait disparaître ce qu'on y avait confié" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: @user)
    closed.project_memberships.create!(user: @autre)
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    task = Recording.compose!(bucket: closed, creator: @user, parent: todoset,
                               recordable: Todo.new, title: "Dans le cercle fermé")
    task.recordable.assignees << @autre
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
    @projet.project_memberships.create!(user: third)

    task = confier("Deux mains", @autre)
    Current.set(user: @user) { task.recordable.assignees << third }

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-group]", 2
    assert_select "[data-testid=assigned-task]", 2
    assert_select "[data-testid=assigned-person]", text: @autre.display_name
    assert_select "[data-testid=assigned-person]", text: third.display_name
  end

  # Et l'inverse : une personne ajoutée par quelqu'un d'autre sur MA tâche n'est
  # pas quelqu'un à qui j'ai confié quoi que ce soit.
  test "une personne ajoutée par un autre ne devient pas mon groupe" do
    third = User.create!(full_name: "Troisième", email_address: "troisieme@semisto.test", password: "motdepasse")
    Membership.create!(user: third, hub: @hub, role: "member")
    @projet.project_memberships.create!(user: third)

    task = confier("Deux mains", @autre)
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
    confier("Tailler les pommiers", @autre)

    les_deux_surfaces do |path|
      assert_select "[data-testid=assigned-scope]", { text: I18n.t("ui.my_assigned_scope"), count: 1 },
        "#{path} : un filtre muet fait douter de tout ce que l'écran montre"
    end
  end

  test "le dépliant des terminées est replié par défaut" do
    confier("Faite", @autre).recordable.complete!(by: @autre)

    les_deux_surfaces do |path|
      assert_select "[data-testid=assigned-completed]", 0, path
      assert_select "[data-testid=assigned-show-completed]", 1, path
    end
  end

  test "déplié, il rend les terminées avec leur date d'achèvement et la personne" do
    confier("Faite", @autre).recordable.complete!(by: @autre)

    les_deux_surfaces(completed: "1") do |path|
      assert_select "[data-testid=assigned-completed] [data-testid=assigned-task-completed]", 1, path
      assert_select "[data-testid=assigned-task-completed-at]", 1,
        "#{path} : « c'est fait » sans « quand » ne répond qu'à la moitié de la question"
      assert_select "[data-testid=assigned-completed-person]", { text: @autre.display_name }, path
      assert_select "[data-testid=assigned-hide-completed]", 1, path
    end
  end

  # Le dépliant est offert MÊME quand rien n'est en attente : c'est justement là
  # qu'on veut voir ce qui a été fait, et un état vide qui dirait « rien de
  # confié » mentirait.
  test "rien en attente laisse quand même la porte des terminées" do
    confier("Faite", @autre).recordable.complete!(by: @autre)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-blank]", 1
    assert_select "[data-testid=assigned-show-completed]", 1
  end

  # Même bornage que le reste de l'écran : la liste des terminées ne survit pas
  # à la perte d'accès non plus.
  test "quitter un projet fait disparaître ce qu'on y avait confié ET terminé" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: @user)
    closed.project_memberships.create!(user: @autre)
    todoset = closed.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    task = Recording.compose!(bucket: closed, creator: @user, parent: todoset,
                               recordable: Todo.new, title: "Dans le cercle fermé")
    Current.set(user: @user) { task.recordable.assignees << @autre }
    task.recordable.complete!(by: @autre)
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get my_assigned_tasks_path(ancienne: 1, completed: "1")
    assert_select "[data-testid=assigned-task-completed]", 0,
      "on garderait un titre qu'on n'a plus le droit de lire"
    assert_select "[data-testid=assigned-completed-blank]", 1
  end

  # Le filtre de vue porte aussi sur le dépliant : sinon la frappe réduirait la
  # liste du haut et laisserait celle du bas intacte.
  test "le filtre porte aussi sur les terminées" do
    confier("Tailler les pommiers", @autre).recordable.complete!(by: @autre)
    confier("Commander le grillage", @autre).recordable.complete!(by: @autre)

    get my_assigned_tasks_path(ancienne: 1, completed: "1", q: "pommiers")
    assert_select "[data-testid=assigned-task-completed]", 1
  end

  # ── #1032 (ISC-882) — chaque ligne situe la tâche ────────────────────────────

  test "la ligne porte le nom de sa liste, à côté du projet" do
    confier("Tailler les pommiers", @autre)

    les_deux_surfaces do |path|
      assert_select "[data-testid=assigned-task-place]", { text: "Chantier", count: 1 }, path
      assert_select "[data-testid=assigned-task-project]", { text: @projet.name, count: 1 }, path
    end
  end

  # Une tâche GROUPÉE porte le nom de sa LISTE, pas celui de son groupe : c'est
  # la liste qui situe (Todolist > TodoGroup > Todo — deux crans à remonter).
  test "une tâche groupée porte le nom de sa liste" do
    group = Recording.compose!(bucket: @projet, creator: @user, parent: @liste,
                                recordable: TodoGroup.new, title: "Semis d'automne")
    confier("Semer les fèves", @autre, parent: group)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task-place]", text: "Chantier"
  end

  test "une tâche hors liste n'affiche ni libellé creux ni séparateur orphelin" do
    confier("Sans liste", @autre, parent: @todoset)

    get my_assigned_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-task]", 1
    assert_select "[data-testid=assigned-task-place]", 0
  end

  # L'arbitrage de #1032 : la carte porte son TABLEAU, pas sa colonne. Ce champ
  # répond à « où est-ce » ; la colonne est un état qui bouge, et l'état a
  # maintenant sa réponse propre avec le dépliant des terminées.
  test "une carte porte le nom de son tableau" do
    carte("Commander le grillage", @autre)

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
    decor_confie("Une")
    get my_assigned_tasks_path(ancienne: 1) # chauffe les caches de schéma
    small = compter_requetes { get my_assigned_tasks_path(ancienne: 1) }
    assert_select "[data-testid=assigned-task]", 4

    decor_confie("Deux")
    large = compter_requetes { get my_assigned_tasks_path(ancienne: 1) }
    assert_select "[data-testid=assigned-task]", 8

    assert_equal small, large,
      "le lieu doit se lire sur les parents préchargés — pas une requête de plus par ligne"
  end

  private

  def les_deux_surfaces(**params)
    [ my_assigned_tasks_path(ancienne: 1, **params), my_tasks_popup_path(tab: "assigned", **params) ].each do |path|
      get path
      assert_response :success, path
      yield path
    end
  end

  # Les quatre formes de ligne de cet écran, confiées à la même personne dans le
  # même projet : en liste, groupée (deux crans sous sa liste), dans une seconde
  # liste, et en carte.
  def decor_confie(suffix)
    @autre_liste ||= Recording.compose!(bucket: @projet, creator: @user, parent: @todoset,
                                        recordable: Todolist.new, title: "Verger haut")
    @groupe ||= Recording.compose!(bucket: @projet, creator: @user, parent: @liste,
                                   recordable: TodoGroup.new, title: "Semis d'automne")
    confier("En liste #{suffix}", @autre)
    confier("Groupée #{suffix}", @autre, parent: @groupe)
    confier("Autre liste #{suffix}", @autre, parent: @autre_liste)
    carte("Carte #{suffix}", @autre)
  end

  def compter_requetes
    n = 0
    probe = ->(_, _, _, _, charge) { n += 1 unless charge[:name].to_s.in?(%w[SCHEMA TRANSACTION CACHE]) }
    ActiveSupport::Notifications.subscribed(probe, "sql.active_record") { yield }
    n
  end

  def confier(title, person, due_on: nil, parent: nil)
    recording = Recording.compose!(bucket: @projet, creator: @user, parent: parent || @liste,
                                   recordable: Todo.new(due_on: due_on), title: title)
    Current.set(user: @user) { recording.recordable.assignees << person }
    recording
  end

  def carte(title, person)
    @tableau ||= @projet.install_tool!(kind: "card_table", name: "Chantiers", creator: @user).root_recording
    @colonne ||= triage_de(@tableau)
    recording = Recording.compose!(bucket: @projet, creator: @user, parent: @colonne,
                                   recordable: Card.new, title: title)
    Current.set(user: @user) { recording.recordable.assignees << person }
    recording
  end

  # Le Triage posé par l'installation de l'outil — il n'y en a qu'un (ISC-121).
  def triage_de(table)
    table.children.where(recordable_type: "CardColumn").includes(:recordable)
           .detect { |c| c.recordable.triage? }
  end
end

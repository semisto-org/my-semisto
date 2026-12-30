require "test_helper"

# « To-do List Templates » — leur bibliothèque, relevée le 2026-08-02 :
# « Save yourself time by creating to-do templates you can drop into any project.
# Everyone on your account can edit and create their own lists from these
# templates. » Deux onglets (Project Templates | To-do List Templates), une carte
# « + New Template », et depuis un todoset « Use a to-do list template… ».
#
# Nous avions les modèles de PROJET, pas ceux de liste. Chez Semisto, chaque
# plantation de jardin-forêt et chaque formation refont la même vingtaine
# d'étapes — les retaper à chaque fois est précisément le travail que ce modèle
# supprime.
class TodolistTemplatesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_by(user: @user, hub: @hub).update!(role: "admin")

    @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @projet.project_memberships.create!(user: @user)
    @todoset = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
  end

  test "un admin crée un modèle et y écrit ses tâches" do
    post hub_settings_todolist_templates_path,
         params: { todolist_template: { name: "Plantation d'un jardin-forêt", description: "Les étapes types." } }
    template = TodolistTemplate.last
    assert_redirected_to hub_settings_todolist_template_path(template)

    patch hub_settings_todolist_template_path(template),
          params: { todolist_template: { name: template.name, description: template.description },
                    items: "Commander les plants\nPréparer le sol\n\nPailler\n" }

    assert_equal [ "Commander les plants", "Préparer le sol", "Pailler" ],
                 template.items.reload.map(&:title),
                 "une ligne vide n'est pas une tâche, et l'ordre saisi est l'ordre gardé"
  end

  test "déposer un modèle crée la liste et ses tâches, dans l'ordre" do
    template = modele_avec("Commander les plants", "Préparer le sol", "Pailler")

    assert_difference -> { Recording.where(recordable_type: "Todolist").count }, 1 do
      assert_difference -> { Recording.where(recordable_type: "Todo").count }, 3 do
        post todoset_template_copy_path(@todoset), params: { template_id: template.id }
      end
    end
    assert_redirected_to todoset_path(@todoset)

    list = @todoset.children.where(recordable_type: "Todolist").last
    assert_equal template.name, list.title
    assert_equal [ "Commander les plants", "Préparer le sol", "Pailler" ],
                 list.children.where(recordable_type: "Todo").order(:created_at).map(&:title)
  end

  # La liste créée est un vrai enregistrement de la spine : sans ça, elle
  # n'aurait ni fil d'activité, ni abonnements, ni corbeille.
  test "la liste déposée est un enregistrement de la spine, avec sa trace" do
    template = modele_avec("Une étape")
    post todoset_template_copy_path(@todoset), params: { template_id: template.id }

    list = @todoset.children.where(recordable_type: "Todolist").last
    assert_equal @projet.id, list.bucket_id
    assert_equal @todoset.id, list.parent_id
    assert Event.exists?(target: list), "la création doit laisser une trace au fil"
  end

  test "la description du modèle devient celle de la liste" do
    template = modele_avec("Une étape")
    template.update!(description: "Le protocole de plantation.")

    post todoset_template_copy_path(@todoset), params: { template_id: template.id }
    list = @todoset.children.where(recordable_type: "Todolist").last
    assert_match "Le protocole de plantation.", list.recordable.description.to_s
  end

  # Le modèle ne porte PAS d'assignés, et c'est écrit : une personne inscrite
  # dans un modèle et absente du projet cible recevrait une tâche invisible dans
  # « Mes tâches » — la règle posée sur l'API des assignations (ISC-440).
  test "aucune tâche déposée n'arrive avec un assigné" do
    template = modele_avec("Une étape")
    post todoset_template_copy_path(@todoset), params: { template_id: template.id }

    list = @todoset.children.where(recordable_type: "Todolist").last
    list.children.where(recordable_type: "Todo").each do |task|
      assert_empty task.recordable.assignees
    end
  end

  test "on ne dépose pas le modèle d'un autre hub" do
    other = TodolistTemplate.create!(hub: hubs(:catalunya), name: "Plantilla", creator: @user)

    # `show_exceptions :rescuable` en test : l'app REND un 404, elle ne lève pas.
    post todoset_template_copy_path(@todoset), params: { template_id: other.id }
    assert_response :not_found
    assert_equal 0, @todoset.children.where(recordable_type: "Todolist").count
  end

  test "on ne dépose pas dans un todoset qu'on ne voit pas" do
    closed = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            access: "invite_only", creator: users(:two))
    closed.project_memberships.find_or_create_by!(user: users(:two))
    # #1170 — le décor est écrit par son membre ; déposer un modèle dans un
    # todoset qu'on ne fait que lire est refusé au modèle : 403.
    elsewhere = ecrire_en_tant_que(users(:two)) do
      closed.install_tool!(kind: "todoset", name: "À faire", creator: users(:two)).root_recording
    end
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")
    template = modele_avec("Une étape")

    post todoset_template_copy_path(elsewhere), params: { template_id: template.id }
    assert_response :forbidden
    assert_equal 0, elsewhere.children.where(recordable_type: "Todolist").count
  end

  test "l'écran des tâches propose d'utiliser un modèle" do
    get todoset_path(@todoset, ancienne: 1)
    assert_select "[data-testid=todoset-use-template]", 1 do |nodes|
      assert_equal new_todoset_template_copy_path(@todoset), nodes.first["href"]
    end
  end

  # L'écran de choix du modèle est celui de l'app React pour un projet ordinaire : la v1 y redirige
  # (`RedirectionReact`), et ses règles y sont tenues par `Colline.test.tsx` (« Utiliser un modèle
  # de liste ») et `api_my_project_hill_chart_test.rb`. Pour une session Academy (écrans React clés
  # par la session), la page v1 reste servie : les trois tests qui suivent la mesurent dans un
  # todoset de session Academy.
  def todoset_de_session_academy
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    [ session, session.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording ]
  end

  # Leur écran de choix explique quoi faire quand la bibliothèque est vide,
  # plutôt que de montrer une grille vide.
  test "sans modèle, l'écran de choix explique au lieu de se taire" do
    _session, todoset = todoset_de_session_academy
    get new_todoset_template_copy_path(todoset)
    assert_response :success
    assert_select "[data-testid=template-copy-blank]", 1
  end

  # La barre remonte au projet ET au todoset : la page courante est le choix du
  # modèle, pas la liste. Chez eux : « Making a Podcast ‹ To-dos ».
  test "la barre de l'écran de choix remonte au todoset" do
    session, todoset = todoset_de_session_academy
    get new_todoset_template_copy_path(todoset)

    assert_select "[data-testid=perma-crumbs] a[href=?]", project_path(session), 1
    assert_select "[data-testid=perma-crumbs] a[href=?]", todoset_path(todoset), 1
  end

  # Les deux onglets (modèles de projet, modèles de liste) sont en React : les deux pages v1 y redirigent.
  test "les pages v1 des deux onglets mènent à leur écran React" do
    get hub_settings_templates_path
    assert_redirected_to "/app/hub/settings/templates"

    get hub_settings_todolist_templates_path
    assert_redirected_to "/app/hub/settings/list-templates"
  end

  test "Adminland mène à la bibliothèque de modèles de liste" do
    get hub_settings_root_path(ancienne: 1)
    assert_select "[data-testid=hub-settings-todolist-templates-link]", 1
  end

  test "un membre ordinaire n'édite pas la bibliothèque" do
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")

    get hub_settings_todolist_templates_path
    assert_redirected_to root_path
  end

  private

  def modele_avec(*titles)
    template = TodolistTemplate.create!(hub: @hub, name: "Plantation", creator: @user)
    titles.each_with_index { |title, i| template.items.create!(title: title, position: i) }
    template
  end

  # ── #811 — les dates RELATIVES ──────────────────────────────────────────────
  # Les modèles de listes Basecamp portent des échéances relatives : à la dépose,
  # l'échéancier se cale sur la date choisie. Sans ça, il faut reposer les vingt
  # échéances d'une plantation à la main à chaque usage — exactement le travail
  # que le modèle existe pour supprimer.
  test "un décalage s'écrit dans la ligne et se relit tel quel" do
    template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)

    patch hub_settings_todolist_template_path(template),
          params: { todolist_template: { name: template.name },
                    items: "Commander les plants | J-7\nPlanter | J\nArroser | J+30\nRanger le matériel\n" }

    items = template.items.reload
    assert_equal [ "Commander les plants", "Planter", "Arroser", "Ranger le matériel" ], items.map(&:title)
    assert_equal [ -7, 0, 30, nil ], items.map(&:due_offset_days)

    # Le champ REAFFICHE les décalages (l'écran React lit ces lignes par l'API, voir
    # `api_my_hub_reglages_projets_test`) : sans ça, rouvrir le modèle pour en corriger le nom
    # les effacerait à l'enregistrement suivant.
    assert_equal [ "Commander les plants | J-7", "Planter | J", "Arroser | J+30", "Ranger le matériel" ], items.map(&:to_line)
  end

  test "déposer un modèle daté pose les échéances à ancrage + décalage" do
    template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)
    template.items.create!(title: "Commander les plants", due_offset_days: -7, position: 0)
    template.items.create!(title: "Planter", due_offset_days: 0, position: 1)
    template.items.create!(title: "Ranger le matériel", position: 2)

    post todoset_template_copy_path(@todoset), params: { template_id: template.id, anchor: "2027-03-01" }
    list = @todoset.children.where(recordable_type: "Todolist").last

    tasks = list.children.where(recordable_type: "Todo").order(:position, :id)
    assert_equal [ Date.new(2027, 2, 22), Date.new(2027, 3, 1), nil ], tasks.map { |t| t.recordable.due_on },
      "J-7, J, et rien du tout pour l'item sans décalage"
  end

  test "sans date choisie, l'échéancier se cale sur aujourd'hui" do
    template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)
    template.items.create!(title: "Planter", due_offset_days: 3, position: 0)

    post todoset_template_copy_path(@todoset), params: { template_id: template.id }
    task = @todoset.children.where(recordable_type: "Todolist").last.children.sole

    assert_equal Date.current + 3, task.recordable.due_on
  end

  # Une date illisible ne doit pas empêcher de déposer le modèle : il reste utile
  # même mal daté.
  test "une date d'ancrage illisible retombe sur aujourd'hui" do
    template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)
    template.items.create!(title: "Planter", due_offset_days: 0, position: 0)

    post todoset_template_copy_path(@todoset), params: { template_id: template.id, anchor: "pas une date" }
    task = @todoset.children.where(recordable_type: "Todolist").last.children.sole

    assert_equal Date.current, task.recordable.due_on
  end

  test "l'écran de dépose offre la date d'ancrage et montre les décalages" do
    template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)
    template.items.create!(title: "Commander les plants", due_offset_days: -7, position: 0)
    _session, todoset = todoset_de_session_academy

    get new_todoset_template_copy_path(todoset)
    assert_response :success
    assert_select "[data-testid=template-anchor]", 1
    assert_equal Date.current.to_s, css_select("[data-testid=template-anchor-field]").sole["value"]
    assert_select "[data-testid=template-item-offset]", text: "J-7"
  end

  # Le titre qui contient une barre verticale ne doit pas être coupé : on ne
  # découpe que si ce qui suit la DERNIÈRE barre est un décalage valide.
  test "un titre qui contient une barre verticale reste entier" do
    template = @hub.todolist_templates.create!(name: "Plantation", creator: @user)

    patch hub_settings_todolist_template_path(template),
          params: { todolist_template: { name: template.name }, items: "Semer | repiquer\nTailler | J+10\n" }

    items = template.items.reload
    assert_equal [ "Semer | repiquer", "Tailler" ], items.map(&:title)
    assert_equal [ nil, 10 ], items.map(&:due_offset_days)
  end
end

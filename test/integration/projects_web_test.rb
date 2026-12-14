require "test_helper"

class ProjectsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub) # make Wallonie the active hub
  end

  test "create a project, then add a Message Board tool" do
    assert_difference -> { Project.count }, 1 do
      post projects_path, params: { project: { name: "Jardin-forêt école", kind: "design" } }
    end
    project = Project.order(:created_at).last
    assert_redirected_to project_path(project)
    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "h1", text: "Jardin-forêt école"

    assert_difference -> { Tool.count } => 1,
                      -> { Recording.where(recordable_type: "MessageBoard").count } => 1 do
      post project_tools_path(project), params: { kind: "message_board", name: "Annonces" }
    end
    follow_redirect!
    get edit_project_path(project, ancienne: 1)
    assert_match "Annonces", response.body
  end

  # Projet 205 (2026-10-05) — un design naît avec son outil « Conception », même
  # si `plan` ne se choisit pas au picker. 2026-10-07 : il n'a plus de tuile (on
  # dessine dans le Semisto Designer), mais le ··· du projet y mène pendant la
  # transition.
  test "un projet design naît avec son outil « Conception », joignable par le ···" do
    post projects_path, params: { project: { name: "Verger neuf", kind: "design" }, tools: %w[todoset] }
    project = Project.order(:created_at).last
    plan = project.tools.find_by(kind: "plan")
    assert plan, "l'outil Conception doit être installé à la création"
    assert_equal "Concept", plan.root_recording.recordable_type

    get project_path(project, ancienne: 1)
    assert_response :success
    assert_not_includes response.body, concept_path(plan.root_recording)
    assert_includes response.body, project_conception_path(project)
  end

  # Michael, 2026-10-28 — « Ce projet doit avoir des timesheets » à la création.
  test "Nouveau projet : un admin active les timesheets dès la création" do
    # Le formulaire est celui de l'app React (`/app/projets/nouveau`) : la page v1 y redirige, et
    # l'écran lit dans GET /api/v1/my/projects/new quels types naissent avec la case cochée (#1284).
    # La case elle-même (cochée d'office pour un design, décochée sinon) est prouvée par
    # `NouveauProjet.test.tsx` (« ?type= » et « la case des timesheets suit le type »).
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    formulaire = JSON.parse(response.body)["new_project"]
    assert_equal %w[design], formulaire["types_avec_timesheets"]

    post projects_path, params: { project: { name: "Cercle pointable", kind: "circle", time_tracking_enabled: "1" } }
    assert Project.find_by(name: "Cercle pointable").time_tracking_enabled?

    # Décocher sur un design est un choix explicite qui gagne sur le défaut.
    post projects_path, params: { project: { name: "Design sans pointage", kind: "design", time_tracking_enabled: "0" } }
    assert_not Project.find_by(name: "Design sans pointage").time_tracking_enabled?
  end

  test "Nouveau projet : un membre non admin a aussi la case (Michael, 2026-10-28)" do
    sign_in_as users(:two)
    post switch_hub_path(@hub)
    # Un membre non admin lit le même formulaire (la case des timesheets y est : types_avec_timesheets).
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    formulaire = JSON.parse(response.body)["new_project"]
    assert_equal %w[design], formulaire["types_avec_timesheets"]

    post projects_path, params: { project: { name: "Cercle d'un membre", kind: "circle", time_tracking_enabled: "1" } }
    projet = Project.find_by(name: "Cercle d'un membre")
    assert projet.time_tracking_enabled?

    # Basculer ensuite reste un geste d'admin (#112).
    patch project_path(projet), params: { project: { time_tracking_enabled: "0" } }
    assert projet.reload.time_tracking_enabled?
  end

  test "un projet cercle ne reçoit pas d'outil « Conception »" do
    post projects_path, params: { project: { name: "Cercle neuf", kind: "circle" }, tools: %w[todoset] }
    assert_not Project.order(:created_at).last.tools.exists?(kind: "plan")
  end

  # 2026-10-28 — l'ajout d'outil vit dans « Réglages du projet », sous les
  # onglets. Params plats inchangés (kind/name/url — ToolsController#create).
  test "le formulaire d'ajout d'outil vit dans les réglages du projet" do
    project = @hub.projects.create!(name: "Cercle modale", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    project.install_tool!(kind: "message_board", creator: @user)

    get edit_project_path(project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=add-tool-form] form[action=?][data-controller~=tool-form]", project_tools_path(project) do
      assert_select "select[name=kind][data-tool-form-target=kind]", 1
      assert_select "[data-tool-form-target=urlRow] input[name=url][data-tool-form-target=urlInput]", 1
      assert_select "input[type=submit][value=?]", I18n.t("ui.reglages_ajouter_bouton")
    end
    get project_path(project, ancienne: 1)
    assert_select "[data-testid=add-tool-trigger]", 0
  end

  # 1076 — suppression dédiée d'un lien externe (Edit/Delete).
  # #808 — la borne du retrait a CHANGÉ : elle n'est plus le TYPE (« seulement un
  # external_link ») mais le CONTENU. Un outil métier VIDE se retire désormais —
  # c'est tout l'objet de l'issue, un « Tableau de cartes » ajouté par erreur
  # restait installé pour toujours — et un outil qui porte du travail est refusé
  # en FRANÇAIS, plus par un 403 muet. Ce test disait l'ancienne règle ; il dit
  # maintenant la nouvelle, avec les deux cas.
  test "un lien externe s'ajoute, devient un onglet externe et se supprime" do
    project = @hub.projects.create!(name: "Cercle liens", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    link = project.install_tool!(kind: "external_link", name: "Site Semisto", url: "https://semisto.org", creator: @user)

    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "a[data-testid=project-tab-#{link.id}][href=?][target=_blank]", "https://semisto.org", text: /Site Semisto/

    assert_difference -> { project.tools.where(kind: "external_link").count }, -1 do
      delete project_tool_path(project, link)
    end
  end

  test "un outil métier se retire s'il est vide, et se refuse s'il porte du travail" do
    project = @hub.projects.create!(name: "Cercle outils", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)
    vide = project.install_tool!(kind: "message_board", name: "Annonces", creator: @user)
    plein = project.install_tool!(kind: "todoset", name: "To-dos", creator: @user)
    Recording.compose!(bucket: project, creator: @user, parent: plein.root_recording,
                       recordable: Todolist.new, title: "Plantations")

    assert_difference -> { project.tools.count }, -1 do
      delete project_tool_path(project, vide)
    end

    delete project_tool_path(project, plein)
    assert_redirected_to edit_project_tool_path(project, plein)
    assert_match(/contient du travail/, flash[:alert])
    assert project.tools.exists?(plein.id)
  end

  # Parité Basecamp — les réglages du projet vivent DANS le menu ••• (overflow),
  # plus dans un bloc inline sur la page.
  test "les réglages du projet sont rendus dans le menu ••• de l'en-tête" do
    project = @hub.projects.create!(name: "Cercle réglages", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)

    get project_path(project, ancienne: 1)
    assert_response :success

    # Un seul point d'entrée réglages : le ••• (overflow) dans l'en-tête.
    assert_select "[data-testid=project-settings-menu] [data-controller~=overflow-menu]" do
      assert_select "[data-testid=overflow-trigger]"
      # Le contenu des réglages est dans le panneau (rendu, masqué par `hidden`).
      assert_select "[data-testid=overflow-panel]" do
        assert_select "form[action=?]", project_path(project) # dossier/template/access…
        assert_select "[data-testid=toggle-time-tracking]" # admin : suivi du temps
        assert_select "a[href=?]", trash_project_path(project) # corbeille
      end
    end
    # Plus de <details> de réglages inline hérité.
    assert_select "details summary", { text: /#{Regexp.escape(I18n.t("ui.reglages_projet"))}/, count: 0 }
  end

  # 1176 — picker d'outils à la création (parité Basecamp).
  test "le formulaire de création expose un picker d'outils" do
    get "/api/v1/my/projects/new", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :success
    formulaire = JSON.parse(response.body)["new_project"]
    kinds = formulaire["outils"].map { _1["kind"] }
    %w[message_board todoset card_table].each { |kind| assert_includes kinds, kind }
  end

  test "créer un projet avec des outils cochés les installe d'emblée" do
    assert_difference -> { Project.count }, 1 do
      # `circle` : un design reçoit en plus sa « Conception », hors picker (testé plus haut).
      post projects_path, params: { project: { name: "Forêt-jardin Yvoir", kind: "circle" },
                                    tools: %w[message_board todoset schedule] }
    end
    project = Project.order(:created_at).last
    kinds = project.tools.pluck(:kind).sort
    assert_equal %w[message_board schedule todoset], kinds
    # un kind non autorisé est ignoré (borné à la liste)
    assert_not_includes kinds, "palette"
  end

  # T5 — la barre permanente du PROJET, relevée sur « Cursus 2026-2027 » le
  # 2026-08-01 : pas de fil (un projet est la racine) mais les avatars des
  # membres + « Invite people », la jauge de santé, et le ··· des réglages.
  test "la page projet porte la barre permanente : membres et réglages" do
    project = Project.create!(hub: @hub, name: "Verger conservatoire", kind: "circle", creator: @user)
    project.project_memberships.create!(user: @user)

    get project_path(project, ancienne: 1)
    assert_response :success

    assert_select "[data-testid=perma-toolbar]" do
      # Zone gauche : le raccourci vers « Qui participe », avec les avatars.
      assert_select "[data-testid=pt-project-people][href=?]", project_people_path(project)
      # La jauge de santé y vivait ; elle est masquée depuis le 2026-08-03 et sa
      # place ne laisse pas de trou — voir `needle_web_test.rb`.
      assert_select "[data-testid=needle-trigger]", 0
      # Zone droite : les réglages, qui vivaient dans le contenu.
      assert_select "[data-testid=project-settings-menu]"
    end

    # Et le ··· n'est PLUS dans le contenu : un seul exemplaire, dans la barre.
    assert_select "[data-testid=project-settings-menu]", 1
  end

  test "un non-membre voit la barre du projet, sans jauge de santé" do
    project = Project.create!(hub: @hub, name: "Chantier voisin", kind: "circle",
                              creator: @user, access: "all_access")

    get project_path(project, ancienne: 1)
    assert_response :success
    # La barre est là (avec « Qui participe » et les réglages). La jauge n'y est
    # plus pour personne depuis le masquage du 2026-08-03 : membre ou non.
    assert_select "[data-testid=perma-toolbar]", 1
    assert_select "[data-testid=needle-trigger]", 0
  end

  # --- P-l : les états secondaires de l'écran projet, épinglés --------------

  # Le badge « Projet archivé » existait sans qu'aucun test ne l'épingle : le
  # retirer par accident n'aurait rougi nulle part. Chez eux, un projet
  # archivé n'est pas observable en lecture seule (archiver = écrire) — le
  # badge est NOTRE forme, consignée au registre.
  test "un projet archivé le dit sous son titre" do
    project = @hub.projects.create!(name: "Cercle clos", kind: "circle", creator: @user, status: "archived")
    project.project_memberships.create!(user: @user)

    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "div", text: /#{I18n.t("ui.projet_archive")}/, minimum: 1
  end

  # L'étanchéité des ENFANTS d'un projet invite_only est épinglée
  # (web_project_access_test) ; l'ÉCRAN projet lui-même ne l'était pas. Le
  # guard existe (`set_project` → 404 si non visible) — ce test le rend
  # irrévocable.
  # #1170 (2026-09-11) — CE TEST A CHANGÉ DE VERDICT. « Il n'y aurait pas de projet
  # secret dans Terranova » (Michael, 2026-09-09) : l'écran s'OUVRE, en lecture
  # seule et bandeau à l'appui, et c'est l'ÉCRITURE qui reste fermée — au modèle.
  test "l'écran d'un projet invite_only s'ouvre en LECTURE SEULE à un non-membre" do
    autre = users(:two)
    project = @hub.projects.create!(name: "Cercle fermé", kind: "circle", creator: @user, access: "invite_only")
    project.project_memberships.create!(user: @user)

    sign_in_as autre
    post switch_hub_path(@hub)
    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=project-readonly-banner]", 1
    assert_select "[data-testid=add-tool-trigger]", 0
    assert_not project.writable_by?(autre)
  end

  # Un projet-TEMPLATE s'ouvre comme un projet normal : aucun bandeau propre.
  # Chez eux, l'écran d'un template n'est pas observable en lecture seule (en
  # créer un = écrire) — l'absence de traitement spécial est consignée au
  # registre comme « non observé, écran normal ».
  test "un projet-template s'ouvre comme un projet normal" do
    project = @hub.projects.create!(name: "Modèle chantier", kind: "circle", creator: @user, is_template: true)
    project.project_memberships.create!(user: @user)

    get project_path(project, ancienne: 1)
    assert_response :success
    assert_select "h1", text: /Modèle chantier/
  end
end

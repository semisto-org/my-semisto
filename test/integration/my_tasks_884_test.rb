require "test_helper"

# #884 — les quatre retours de Michael du 2026-08-24 sur « Mes tâches ».
#
# L'écran vit en DEUX surfaces (page pleine et popup, #784) qui partagent leurs
# partials : chaque correction doit donc valoir pour les deux, et les tests le
# vérifient sur les deux plutôt que de le supposer.
class MyTasks884Test < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @user.update!(full_name: "Michael Brasseur")
    @autre.update!(full_name: "Maïlys Vanloo")
    sign_in_as @user
    post switch_hub_path(@hub)

    # LE DÉCOR EXIGÉ : au moins deux pôles différents ET un projet sans pôle.
    # Un décor mono-pôle ne prouverait rien de la couleur.
    @hub.ensure_default_poles!
    @academy = @hub.poles.find { |p| p.canonical_key == "academy" }
    @design = @hub.poles.find { |p| p.canonical_key == "design_lab" }
    assert @academy && @design, "le décor a besoin des deux pôles"

    @p_academy = projet("Cursus 2026", pole: @academy)
    @p_design = projet("Jardin Dupont", pole: @design)
    @p_sans = projet("Cercle IT", pole: nil)
  end

  def projet(nom, pole:)
    p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: @user, pole: pole)
    p.project_memberships.find_or_create_by!(user: @user)
    p
  end

  def tache(projet, titre, assignee: @user)
    todoset = projet.tools.find_by(kind: "todoset")&.root_recording ||
              projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    liste = todoset.children.find { |c| c.recordable_type == "Todolist" } ||
            Recording.compose!(bucket: projet, creator: @user, parent: todoset,
                               recordable: Todolist.new, title: "Plantation")
    rec = Recording.compose!(bucket: projet, creator: @user, parent: liste,
                             recordable: Todo.new, title: titre)
    # `assigner:` explicite : « Ce que j'ai confié » se lit sur la LIGNE
    # d'assignation (`confiees_par`), pas sur la liste d'assignés. Sans lui, une
    # tâche confiée à quelqu'un d'autre n'apparaîtrait nulle part — et le test
    # de l'onglet mesurerait le vide.
    TodoAssignment.create!(todo: rec.recordable, user: assignee, assigner: @user)
    rec
  end

  def les_deux_surfaces
    [ my_tasks_path(ancienne: 1), my_tasks_popup_path ].each do |chemin|
      get chemin
      assert_response :success, chemin
      yield chemin
    end
  end

  # ── A — « Tâches prioritaires », et une séparation nette ───────────────────

  test "la zone s'appelle « Tâches prioritaires » sur les DEUX surfaces" do
    tache(@p_academy, "Préparer la session")

    les_deux_surfaces do |chemin|
      assert_select "[data-testid=up-next]", 1, chemin
      assert_match I18n.t("ui.up_next_title"), response.body, chemin
      assert_no_match(/À suivre/, response.body, "#{chemin} : plus aucune occurrence de l'ancien nom")
    end
  end

  test "la phrase qui enseigne la flèche reste, et suit le nouveau nom" do
    les_deux_surfaces do |chemin|
      assert_select "[data-testid=up-next-blank]", 1, chemin
      assert_match(/flèche ↑/, response.body, chemin)
      assert_match(/prioritaires/i, I18n.t("ui.up_next_blank"))
    end
  end

  test "la séparation entre les prioritaires et la suite se voit" do
    tache(@p_academy, "Préparer la session")

    les_deux_surfaces do |chemin|
      # La zone prioritaire est un BLOC À PART (encadré), pas un titre suivi du reste.
      classes = css_select("[data-testid=up-next]").first["class"].to_s
      assert_match(/border/, classes, "#{chemin} : la zone prioritaire est encadrée")
      # …et la suite porte son propre intitulé, sinon on ne sait pas où elle commence.
      assert_select "[data-testid=my-tasks-others-title]", 1, chemin
    end
  end

# Ajouté à la relecture. « Prioritaires DÉTACHÉES » est la promesse du titre de
# l'issue, et rien ne la tenait : en retirant le `reject` qui les sort de la
# liste principale, la suite restait verte. Une tâche affichée aux deux endroits
# se coche à un endroit et reste ouverte à l'autre — c'est le genre de défaut
# qu'on met des semaines à nommer.
test "une tâche prioritaire QUITTE la liste principale — elle n'est pas montrée deux fois" do
  rec = tache(@p_academy, "Préparer la session")
  UpNextItem.toggle!(user: @user, recording: rec)

  les_deux_surfaces do |chemin|
    # Le testid dit à quelle SECTION la ligne appartient : `up-next-item` dans
    # les prioritaires, `my-task` dans la suite.
    assert_select "[data-testid=up-next-item]", 1, "#{chemin} : la tâche est dans les prioritaires"
    assert_select "[data-testid=my-task]", false,
      "#{chemin} : détachée veut dire RETIRÉE d'en dessous — sinon on la coche ici et elle reste ouverte là"
  end
end

  # ── C — les couleurs de pôle ───────────────────────────────────────────────

  test "le libellé de projet porte la couleur douce de SON pôle" do
    tache(@p_academy, "Préparer la session")
    tache(@p_design, "Relever le terrain")
    tache(@p_sans, "Migrer le DNS")

    aide = ApplicationController.helpers
    les_deux_surfaces do |chemin|
      pastilles = css_select("[data-testid=my-tasks-project-name]")
      assert_operator pastilles.size, :>=, 3, chemin

      par_pole = pastilles.to_h { |n| [ n["data-pole"], n["style"].to_s ] }
      assert_includes par_pole["academy"], aide.pole_soft_bg(@p_academy), "#{chemin} : grenade en fond"
      assert_includes par_pole["design_lab"], aide.pole_soft_bg(@p_design), "#{chemin} : artichaud en fond"
      # Et le projet SANS pôle retombe sur le prune par défaut — le cas qu'un
      # décor mono-pôle ne verrait jamais.
      assert_includes par_pole["default"], aide.pole_soft_bg(@p_sans)
      assert_includes par_pole["default"], "#5b5781"
    end
  end

  test "le texte prend l'encre PLEINE du pôle — pas du blanc sur un fond à 12 %" do
    tache(@p_academy, "Préparer la session")
    get my_tasks_path(ancienne: 1)
    style = css_select("[data-testid=my-tasks-project-name][data-pole=academy]").first["style"].to_s
    assert_includes style, "color: #b01a19", "l'encre pleine sur son fond clair — lisible"
    assert_no_match(/color:\s*(#fff|white)/i, style)
  end

  test "aucune seconde palette n'est créée — les helpers existants sont appelés" do
    src = Rails.root.join("app/views/my_tasks/_group.html.erb").read +
          Rails.root.join("app/views/my_tasks/_assigned_content.html.erb").read +
          Rails.root.join("app/views/my_tasks/_assigned_row.html.erb").read
    assert_match(/pole_soft_bg/, src)
    assert_match(/pole_color/, src)
    assert_no_match(/#b01a19|#6d7a00|#ef9b0d|#234766/, src,
                    "une couleur de pôle recopiée dans une vue est une seconde palette qui commence")
  end

  # ── B — « Ce que j'ai confié » au niveau du premier onglet ─────────────────

  test "l'onglet confié adopte le gabarit de ligne du premier" do
    tache(@p_academy, "Relire le programme", assignee: @autre)

    [ my_assigned_tasks_path(ancienne: 1), my_tasks_popup_path(tab: "assigned") ].each do |chemin|
      get chemin
      assert_response :success, chemin
      ligne = css_select("[data-testid=assigned-task]").first
      assert ligne, "#{chemin} : une ligne confiée"
      # Même densité et même gabarit que `_row` : `py-1`, `text-sm`, `gap-2`.
      assert_match(/py-1\b/, ligne["class"].to_s, "#{chemin} : même densité que l'onglet principal")
      assert_match(/text-sm/, ligne["class"].to_s, chemin)
      # …et la pilule de projet colorée par son pôle, comme dans `_group`.
      assert_select "[data-testid=assigned-task-project][data-pole=academy]", 1, chemin
    end
  end

  # ── D — le geste d'archivage, et SURTOUT son retour ────────────────────────

  test "chaque ligne porte un geste d'archivage, à côté de la flèche" do
    tache(@p_academy, "Préparer la session")

    les_deux_surfaces do |chemin|
      assert_select "[data-testid=my-task-archive]", 1, chemin
      assert_select "[data-testid=up-next-add]", 1, chemin
    end
  end

  test "archiver depuis la POPUP ramène sur la popup, pas sur la page de fond" do
    t = tache(@p_academy, "Préparer la session")

    patch archive_my_task_path(t, popup: "1", tab: "mine", q: "", completed: nil)
    # C'EST LE TEST QUI COMPTE : `redirect_back` renverrait sur la page de fond,
    # qui ne porte pas le frame — la modale se viderait sous les doigts (#784).
    assert_redirected_to my_tasks_popup_path(tab: "mine")
  end

  test "archiver depuis la popup conserve l'onglet, le filtre et le dépli" do
    t = tache(@p_academy, "Préparer la session")

    patch archive_my_task_path(t, popup: "1", tab: "mine", q: "session", completed: "1")
    assert_redirected_to my_tasks_popup_path(tab: "mine", q: "session", completed: "1")
  end

  test "archiver depuis la PAGE PLEINE reste sur l'écran" do
    t = tache(@p_academy, "Préparer la session")

    patch archive_my_task_path(t), headers: { "HTTP_REFERER" => my_tasks_path }
    assert_redirected_to my_tasks_path
  end

  test "la tâche est ARCHIVÉE — pas supprimée — et quitte la liste" do
    t = tache(@p_academy, "Préparer la session")
    tache(@p_design, "Relever le terrain")

    patch archive_my_task_path(t, popup: "1")
    t.reload
    assert_equal "archived", t.status, "c'est bien un archivage, pas une suppression déguisée"
    assert_not_nil t.archived_at
    assert Recording.exists?(t.id), "l'enregistrement existe toujours"

    get my_tasks_popup_path
    assert_no_match(/Préparer la session/, response.body, "elle a quitté la liste")
    assert_match(/Relever le terrain/, response.body, "…et les autres sont toujours là")
  end

  test "une tâche archivée par erreur reste restaurable par la spine" do
    t = tache(@p_academy, "Préparer la session")
    patch archive_my_task_path(t, popup: "1")

    # Le chemin EXISTANT de la spine — aucun second mécanisme n'a été introduit.
    t.reload.restore!
    assert_equal "active", t.reload.status

    get my_tasks_popup_path
    assert_match(/Préparer la session/, response.body, "elle est revenue dans la liste")
  end

  test "on n'archive pas une tâche d'un projet qu'on ne voit pas" do
    prive = Project.create!(hub: @hub, name: "Cercle fermé", kind: "circle",
                            creator: @user, access: "invite_only")
    prive.project_memberships.where.not(user: User.nova).destroy_all
    prive.project_memberships.find_or_create_by!(user: @user)
    t = tache(prive, "Secret")

    # `@autre` est MEMBRE DU HUB mais pas du projet — et surtout pas admin.
    # Se connecter en admin ne prouverait rien : un admin de hub voit tout, et
    # le test passerait sur un contrôleur sans aucune garde.
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    Membership.find_by(user: @autre, hub: @hub).update_column(:role, "member")
    sign_in_as @autre
    post switch_hub_path(@hub)

    patch archive_my_task_path(t, popup: "1")
    assert_response :not_found
    assert_equal "active", t.reload.status
  end
end

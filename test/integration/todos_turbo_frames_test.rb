require "test_helper"

# Boucle TURBO FRAMES (décision Michael 2026-08-05 — registre § Décisions de
# traitement) : chez eux, les gestes de ligne sont REMOTE — l'écran ne bouge
# pas. Chez nous, chaque geste rechargeait la page avec une ancre. La couche
# Frames rend les gestes EN PLACE, et le sans-JS reste le repli : les pages
# `?edition=…` rendent des pages complètes, le frame ne fait que les emballer.
#
# TF-a — le CADRE par ligne :
#   - chaque ligne (et tous ses états : édition, insertion, déplacement, copie,
#     corbeille) vit dans son `<turbo-frame id="todo_line_<id>">` — cliquer un
#     geste du menu remplace le contenu DU CADRE, sans navigation ;
#   - les liens qui QUITTENT la ligne (titre, Ouvrir, renvoi de série) visent
#     `_top` — sans quoi la page tâche se chargerait DANS la ligne ;
#   - les soumissions qui changent la GÉOGRAPHIE de l'écran (insérer — la
#     nouvelle ligne naît HORS du cadre d'origine —, déplacer, copier,
#     archiver, corbeille) sortent du cadre en attendant leurs streams (TF-b) ;
#   - la page de LISTE rend les mêmes cadres : les gestes y marchent en place
#     aussi — le reste de T-k, soldé par la même mécanique.
#
# Ce que l'intégration NE PROUVE PAS (pas de JS ici) : l'absence réelle de
# navigation. C'est le travail de la sonde e2e `todo_frames_check.mjs`.
class TodosTurboFramesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @task = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: Todo.new, title: "Réparer la clôture")
    @other_one = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: Todo.new, title: "Commander le grillage")
  end

  def framed(id = @task.id)
    css_select("turbo-frame#todo_line_#{id}").first
  end

  # ── Le cadre ────────────────────────────────────────────────────────────────

  test "chaque ligne vit dans son turbo-frame, sur l'écran To-dos ET la page de liste" do
    get todoset_path(@set, ancienne: 1)
    assert framed, "la ligne est emballée dans turbo-frame#todo_line_<id>"
    assert framed(@other_one.id)
    assert_equal 1, framed.css("li").size, "le cadre au repos contient la ligne, rien d'autre"

    get todolist_path(@selected_list, ancienne: 1)
    assert framed, "la page de LISTE rend les MÊMES cadres — les gestes y marchent en place aussi"
  end

  test "l'édition s'ouvre DANS le cadre — le formulaire remplace la ligne, le repli sans JS reste entier" do
    get todoset_path(@set, edition: @task.id, ancienne: 1)
    form = framed.css("[data-testid=todo-edit-form]").first
    assert form, "le formulaire d'édition vit dans le cadre de SA ligne"
    assert_nil form["data-turbo-frame"], "sa soumission reste dans le cadre : la ligne revient en place"
    cancel = framed.css("[data-testid=todo-edit-cancel]").first
    assert_nil cancel["data-turbo-frame"], "Annuler restaure la ligne dans le cadre, sans navigation"
  end

  test "les cartes déplacement, copie et corbeille s'ouvrent dans le cadre" do
    { deplacement: "todo-move-form", copie: "todo-copy-form" }.each do |param, testid|
      get todoset_path(@set, param => @task.id, ancienne: 1)
      assert framed.css("[data-testid=#{testid}]").first, "la carte #{param} vit dans le cadre"
    end
    get todoset_path(@set, corbeille: @task.id, ancienne: 1)
    assert framed.css("#corbeille-#{@task.id}").first, "la carte corbeille aussi"
  end

  # ── Les sorties de cadre ────────────────────────────────────────────────────

  test "les liens qui quittent la ligne visent _top" do
    series = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                               recordable: Todo.new(due_on: Date.current, recurrence: "weekly", recurrence_role: "series"),
                               title: "Arroser la serre")
    TodoSeries.new(series.recordable).seed!
    get todoset_path(@set, ancienne: 1)

    title = framed.css("a[href='#{todo_path(@task)}']").find { |a| a.text.strip == @task.title }
    assert_equal "_top", title["data-turbo-frame"], "le TITRE ouvre la page tâche en pleine page, pas dans la ligne"

    open = framed.css("[data-testid=todo-line-open]").first
    assert_equal "_top", open["data-turbo-frame"], "« Ouvrir » aussi"

    occurrence = css_select("[data-testid=todo-instance-badge]").first
    assert_equal "_top", occurrence["data-turbo-frame"], "le renvoi d'une occurrence vers sa série aussi"
  end

  test "les soumissions qui changent la géographie sortent du cadre (avant leurs streams)" do
    # TF-c — l'insertion vise le cadre de LISTE : la réponse re-rend le bloc,
    # la nouvelle ligne est dedans — la tâche naît EN PLACE.
    get todoset_path(@set, insertion: @task.id, ancienne: 1)
    insert_form = framed.css("[data-testid=todo-insert-form]").first
    assert_equal "todolist_#{@selected_list.id}", insert_form["data-turbo-frame"],
      "la ligne insérée naît hors du cadre d'ORIGINE mais DANS le bloc de liste — c'est lui qu'on recharge, en place"

    get todoset_path(@set, deplacement: @task.id, ancienne: 1)
    assert_equal "_top", framed.css("[data-testid=todo-move-form]").first["data-turbo-frame"]

    get todoset_path(@set, copie: @task.id, ancienne: 1)
    assert_equal "_top", framed.css("[data-testid=todo-copy-form]").first["data-turbo-frame"]

    # TF-b — archiver et corbeille restent DANS le cadre : leur réponse est un
    # stream `remove`, la ligne disparaît en place.
    get todoset_path(@set, corbeille: @task.id, ancienne: 1)
    trash_form = framed.css("form[action='#{trash_recording_path(@task)}']").first
    assert_nil trash_form["data-turbo-frame"], "la corbeille répond par un remove — plus besoin de sortir du cadre"

    get todoset_path(@set, ancienne: 1)
    archive_form = framed.css("form[action='#{archive_recording_path(@task)}']").first
    assert_nil archive_form["data-turbo-frame"], "l'archivage aussi"
  end

  # ── TF-b : la fin de vie retire la ligne EN PLACE ───────────────────────────

  test "la corbeille depuis le cadre répond par le RETRAIT du cadre — la ligne disparaît sans bouger l'écran" do
    patch trash_recording_path(@task), params: { retour: "todoset" }, headers: request_headers(@task.id)
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html; charset=utf-8", response.content_type
    assert_select "turbo-stream[action=remove][target=todo_line_#{@task.id}]"
    assert_equal "trashed", @task.reload.status
  end

  test "l'archivage depuis le cadre répond par le retrait — et emmène toujours sa descendance" do
    under = Recording.compose!(bucket: @project, creator: @user, parent: @task,
                              recordable: Todo.new, title: "Sous-tâche")
    patch archive_recording_path(@task), params: { retour: "todoset" }, headers: request_headers(@task.id)
    assert_response :success
    assert_select "turbo-stream[action=remove][target=todo_line_#{@task.id}]"
    assert_equal "archived", @task.reload.status
    assert_equal "archived", under.reload.status, "l'EN BLOC (ISC-363) ne change pas avec le stream"
  end

  test "sans cadre, la fin de vie garde sa redirection — page d'item, sans JS" do
    patch trash_recording_path(@task), params: { retour: "todoset" }
    assert_response :redirect
    assert_equal "trashed", @task.reload.status
  end

  # ── TF-c : le BLOC de liste en place ────────────────────────────────────────

  test "le bloc de liste vit dans son cadre, les cadres de ligne imbriqués dedans" do
    get todoset_path(@set, ancienne: 1)
    block = css_select("turbo-frame#todolist_#{@selected_list.id}").first
    assert block, "le bloc de liste entier est un cadre"
    assert block.css("turbo-frame#todo_line_#{@task.id}").any?,
      "les cadres de ligne restent imbriqués — le ciblage se fait par id"
  end

  test "le rename et l'insertion en tête s'ouvrent DANS le cadre de liste et y soumettent" do
    get todoset_path(@set, edition_liste: @selected_list.id, ancienne: 1)
    block = css_select("turbo-frame#todolist_#{@selected_list.id}").first
    form = block.css("[data-testid=todolist-edit-form]").first
    assert form, "le formulaire du rename vit dans le cadre du bloc"
    assert_nil form["data-turbo-frame"], "sa soumission revient par extraction : l'en-tête à jour, en place"

    get todoset_path(@set, insertion_tete: @selected_list.id, ancienne: 1)
    block = css_select("turbo-frame#todolist_#{@selected_list.id}").first
    form = block.css("[data-testid=todo-insert-form]").first
    assert form, "le formulaire d'insertion en tête vit dans le cadre"
    assert_nil form["data-turbo-frame"],
      "sa soumission revient par extraction — la nouvelle tâche EST dans le bloc re-rendu : elle naît en place"
  end

  test "archiver une LISTE depuis son cadre répond par le retrait du bloc — en bloc (ISC-363) intact" do
    patch archive_recording_path(@selected_list), params: { retour: "todoset" },
          headers: { "Turbo-Frame" => "todolist_#{@selected_list.id}", "Accept" => "text/vnd.turbo-stream.html, text/html" }
    assert_response :success
    assert_select "turbo-stream[action=remove][target=todolist_#{@selected_list.id}]"
    assert_equal "archived", @selected_list.reload.status
    assert_equal "archived", @task.reload.status, "la liste emmène ses tâches"
  end

  test "les gestes hill de l'en-tête sortent en pleine page — ils redessinent le bloc hill, hors du cadre" do
    get todoset_path(@set, ancienne: 1)
    follow = css_select("form[action='#{track_on_hill_todolist_path(@selected_list)}']").first
    assert_equal "_top", follow["data-turbo-frame"],
      "suivre/ne plus suivre changent le bloc Hill en haut d'écran : une extraction de cadre le laisserait périmé"
  end

  test "la bascule d'achèvement reste DANS le cadre — cocher ne bouge pas l'écran" do
    get todoset_path(@set, ancienne: 1)
    toggle = framed.css("form[action='#{todo_path(@task)}']").first
    assert toggle, "la case de la ligne"
    assert_nil toggle["data-turbo-frame"],
      "sa redirection revient à l'écran, le cadre en extrait la ligne à jour — l'écran n'a pas bougé"
  end

  # ── Le formulaire partagé garde ses deux vies ───────────────────────────────

  test "le même partiel : l'édition soumet dans le cadre, l'insertion en sort — par le local form_target" do
    get todoset_path(@set, new_task: @selected_list.id, ancienne: 1)
    form = css_select("[data-testid=todo-add-form]").first
    assert_nil form["data-turbo-frame"], "l'ajout au pied vit HORS des cadres de ligne : rien à cibler"
  end

  # ── Les réponses de cadre : la ligne reste EN PLACE même quand elle plie ────

  FRAME_HEADERS = { "Turbo-Frame" => nil, "Accept" => "text/vnd.turbo-stream.html, text/html" }.freeze

  def request_headers(id) = { "Turbo-Frame" => "todo_line_#{id}", "Accept" => "text/vnd.turbo-stream.html, text/html" }

  test "cocher depuis le cadre répond par le REMPLACEMENT du cadre — la ligne cochée reste visible" do
    patch todo_path(@task), headers: request_headers(@task.id)
    assert_response :success
    assert_equal "text/vnd.turbo-stream.html; charset=utf-8", response.content_type
    assert_select "turbo-stream[action=replace][target=todo_line_#{@task.id}]" do
      assert_select "li.todo-line", 1
    end
    assert @task.recordable.reload.completed?,
      "sans le remplacement, la tâche accomplie partirait sous le pli : cadre ABSENT de la réponse, ligne périmée à l'écran"
  end

  test "cocher SANS cadre (page tâche, sous-tâches, sans JS) garde la redirection" do
    patch todo_path(@task)
    assert_response :redirect
  end

  test "enregistrer l'édition depuis le cadre répond par le remplacement — formulaire refermé, ligne à jour" do
    patch todo_path(@task), headers: request_headers(@task.id),
          params: { todo: { title: "Titre corrigé", completed: "1" }, contexte: "todoset" }
    assert_response :success
    assert_select "turbo-stream[action=replace][target=todo_line_#{@task.id}]" do
      assert_select "[data-testid=todo-edit-form]", 0
      assert_select "li.todo-line", 1
    end
    assert @task.recordable.reload.completed?, "la case cochée du formulaire a joué (finitions) — et la ligne est restée en place"
  end
end

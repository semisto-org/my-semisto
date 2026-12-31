require "test_helper"

# Passe FINITIONS To-dos (décisions Michael 2026-08-05, registre § Décisions de
# traitement) — six morceaux après la boucle T-d→T-m :
#
#   1. la ligne garde son aplat tant que son MENU est ouvert (leur `selected`,
#      VISUAL-SPEC §17) — une règle `:has` posée HORS `@layer` ;
#   2. la Corbeille de ligne passe par une CONFIRMATION (règle Michael :
#      « il faut toujours une confirmation quand on supprime un élément ») —
#      une carte en place, style des six gestes, qui ANNONCE la destination
#      (doctrine `_confirm_delete` : le prix, jamais « es-tu sûr ? ») ; et le
#      ··· des pages d'item confirme PAR DÉFAUT ;
#   3. la case du formulaire d'ÉDITION devient le VRAI contrôle d'achèvement
#      (« un champ qui s'affiche sans rien déclencher est un bouton qui ment »,
#      principe de #598 ; leur case d'édition est réelle — §17) ;
#   4. la page de LISTE rend ses boosts (la spine les portait, aucun écran ne
#      les montrait — la page tâche les rend, écart interne soldé) ;
#   5. le hill : toast de fraîcheur sur un snapshot vieux (leur « It's been a
#      while… ») + libellé du point à DROITE du point (mesuré §19).
class TodosFinishingsTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @watcher = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    [ @user, @watcher ].each { |u| @project.project_memberships.create!(user: u) }
    Membership.find_or_create_by!(user: @watcher, hub: @hub) { |m| m.role = "member" }
    @set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @user).root_recording
    @selected_list = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                                recordable: Todolist.new, title: "Sprint")
    @task = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                                recordable: Todo.new, title: "Réparer la clôture")
  end

  # ── 1. L'aplat tenu menu ouvert ─────────────────────────────────────────────

  test "la ligne porte le crochet .todo-line, et la règle :has vit hors @layer" do
    get todoset_path(@set, ancienne: 1)
    assert_response :success
    assert css_select("li.todo-line").any?,
      "la ligne porte la classe-crochet de l'aplat menu-ouvert"

    css = File.read(Rails.root.join("app/assets/tailwind/application.css"))
    assert_includes css, %(.todo-line:has([data-overflow-menu-target="panel"]:not([hidden]))),
      "la règle :has existe — l'aplat tient tant que le panneau du menu est ouvert, souris partie comprise"
  end

  # ── 2. La confirmation corbeille ────────────────────────────────────────────

  test "la Corbeille de ligne est un LIEN vers sa carte — plus d'envoi direct depuis le panneau" do
    get todoset_path(@set, ancienne: 1)
    panel = css_select("[data-testid=todo-line-menu-panel]").first

    link = panel.css("[data-testid=todo-line-trash]").first
    assert_equal "a", link.name, "la Corbeille du panneau est un lien, pas un bouton qui commet"
    assert_includes link["href"], "corbeille=#{@task.id}"

    forms = panel.css("form").map { |f| f["action"].to_s }
    assert_not_includes forms, trash_recording_path(@task),
      "aucun formulaire du panneau n'envoie à la corbeille sans confirmation"
  end

  test "la carte ?corbeille annonce la destination et porte le vrai bouton" do
    get todoset_path(@set, corbeille: @task.id, q: "clôture", ancienne: 1)
    card = css_select("#corbeille-#{@task.id}").first
    assert card, "la carte de confirmation s'ouvre en place, comme les six gestes"

    assert_includes card.text, I18n.t("ui.corbeille_annonce", title: @task.title),
      "la carte annonce la DESTINATION (récupérable), pas un « es-tu sûr ? »"

    form = card.css("form[action='#{trash_recording_path(@task)}']").first
    assert form, "le vrai bouton vit dans la carte"
    assert_equal "todoset", form.css("input[name=retour]").first&.[]("value"),
      "le geste confirmé revient à la liste, état de vue compris"
    assert_equal "clôture", form.css("input[name=q]").first&.[]("value")
    assert card.css("a").any? { |a| a.text.strip == I18n.t("ui.annuler") },
      "« Annuler » referme la carte sans JavaScript"
  end

  test "le ··· d'une page d'item confirme la corbeille PAR DÉFAUT" do
    # Session Academy : la page v1 d'un document d'un projet ordinaire est celle de l'app React (#294), dont
    # la corbeille confirmée est dans `Document.test.tsx` (« corbeille : la question nomme le groupe »).
    session = session_academy!(hub: @hub, user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: session, creator: @user, parent: vault,
                             recordable: Document.new, title: "Charte du lieu")
    get document_path(doc)
    assert_response :success
    form = css_select("form[action='#{trash_recording_path(doc)}']").first
    assert form, "le ··· de la page porte le geste corbeille"
    assert form["data-turbo-confirm"].present?,
      "sans texte explicite de l'appelant, la confirmation PAR DÉFAUT s'applique — règle Michael 2026-08-05"
  end

  # ── 3. La case d'édition, vrai contrôle ─────────────────────────────────────

  test "le formulaire d'édition porte une VRAIE case d'achèvement ; la création garde le span inerte" do
    get todoset_path(@set, edition: @task.id, ancienne: 1)
    form = css_select("[data-testid=todo-edit-form]").first
    actual_checkbox = form.css("input[type=checkbox][name='todo[completed]']").first
    assert actual_checkbox, "la case de l'édition est un input — un contrôle inerte est un bouton qui ment (#598)"
    assert form.css("input[type=hidden][name='todo[completed]']").any?,
      "le champ caché permet de DÉCOCHER (rouvrir) en soumettant"

    get todoset_path(@set, nouvelle_tache: @selected_list.id, ancienne: 1)
    form = css_select("[data-testid=todo-add-form]").first
    assert_empty form.css("input[name='todo[completed]']"),
      "à la création, cocher une tâche qui n'existe pas ne veut rien dire — le span reste"
  end

  test "enregistrer l'édition avec la case cochée ACHÈVE par le moteur réel — guetteurs prévenus" do
    @task.recordable.completion_watcher_ids = [ @watcher.id ]

    assert_difference -> { Notification.where(recipient: @watcher, kind: "todo_completed").count }, 1 do
      patch todo_path(@task), params: { todo: { title: @task.title, completed: "1" }, contexte: "todoset" }
    end
    task = @task.recordable.reload
    assert task.completed?
    assert_equal @user, task.completer, "c'est complete! qui a joué, pas un update! muet"

    patch todo_path(@task), params: { todo: { title: @task.title, completed: "0" }, contexte: "todoset" }
    assert_not @task.recordable.reload.completed?, "décocher rouvre"

    patch todo_path(@task), params: { todo: { title: "Titre corrigé" }, contexte: "todoset" }
    assert_not @task.recordable.reload.completed?,
      "sans la clé, l'état ne bouge pas — l'édition d'un titre n'achève rien"
  end

  test "une SÉRIE n'offre pas la case, et le contrôleur l'ignore" do
    series = Recording.compose!(bucket: @project, creator: @user, parent: @selected_list,
                               recordable: Todo.new(due_on: Date.current, recurrence: "weekly",
                                                    recurrence_role: "series"),
                               title: "Arroser la serre")
    get todoset_path(@set, edition: series.id, ancienne: 1)
    form = css_select("[data-testid=todo-edit-form]").first
    assert_empty form.css("input[name='todo[completed]']"),
      "une série ne se coche pas : c'est le planning, pas le travail (#601)"

    patch todo_path(series), params: { todo: { title: series.title, completed: "1" }, contexte: "todoset" }
    assert_not series.recordable.reload.completed?
  end

  # ── 4. Les boosts de la page de liste ───────────────────────────────────────

  test "la page de liste rend ses boosts et son composeur" do
    Boost.create!(boostable: @selected_list, booster: @watcher, content: "🌱")
    get todolist_path(@selected_list, ancienne: 1)
    assert_response :success
    assert_includes response.body, "🌱"
    assert css_select("[data-testid=boost-composer]").any?,
      "la liste se booste depuis sa page — la spine le portait, l'écran le montre"
  end

  # ── 5. Le hill : fraîcheur et libellé ───────────────────────────────────────

  def set_snapshot(age:)
    post track_on_hill_todolist_path(@selected_list)
    snap = Recording.compose!(bucket: @project, creator: @user, parent: @set,
                              recordable: HillChartSnapshot.new(positions: { @selected_list.id.to_s => @selected_list.recordable.reload.hill_position }),
                              title: "Point d'étape")
    snap.update!(created_at: age)
    snap
  end

  test "un snapshot vieux de plus de 7 jours lève le toast de fraîcheur ; un frais non" do
    set_snapshot(age: 10.days.ago)
    get todoset_path(@set, ancienne: 1)
    toast = css_select("[data-testid=hill-stale-toast]").first
    assert toast, "leur « It's been a while since the last update » — seuil consigné : 7 jours"
    assert_includes toast.text, I18n.t("ui.hill_toast_stale")

    Recording.where(recordable_type: "HillChartSnapshot").update_all(created_at: 1.day.ago)
    get todoset_path(@set, ancienne: 1)
    assert_empty css_select("[data-testid=hill-stale-toast]"),
      "un hill à jour ne réclame rien"
  end

  # #1035 (ISC-891) — CE BANC A CHANGÉ DE RÈGLE, À DESSEIN.
  #
  # Il tenait le dessin d'avant : un `<text>` SVG posé À DROITE du point, qui
  # basculait à gauche au-delà de p=75. La colline s'étire maintenant sur toute
  # la largeur (`preserveAspectRatio="none"`), et un `<text>` dans un SVG étiré
  # serait déformé — étiquettes et points sont donc des éléments HTML posés en
  # pourcentage. Le libellé vit AU-DESSUS de son point, relié par un trait, ce
  # que l'issue demande explicitement.
  #
  # Ce que la règle garde de l'ancienne, et qui est sa vraie raison d'être :
  # PRÈS DES BORDS, l'étiquette ne doit pas sortir du cadre. Elle est donc
  # centrée sur son point au milieu, calée à GAUCHE sous 20 % et à DROITE
  # au-delà de 80 % — les seuils du partiel et du contrôleur `hill_curve`, qui
  # doivent rester d'accord sous peine de voir une étiquette sauter au
  # rechargement.
  test "l'étiquette d'un point ne sort jamais du cadre, quel que soit le bord" do
    post track_on_hill_todolist_path(@selected_list)
    get todoset_path(@set, ancienne: 1)
    p = @selected_list.recordable.reload.hill_position.to_i
    assert_operator p, :<, 20, "le départ posé par `track_on_hill` est bien dans la zone de gauche"

    label = css_select("[data-hill-pager-target=dotLabel]").first
    assert label, "chaque point porte son étiquette"
    assert_includes label["class"], "translate-x-0", "près du bord GAUCHE, l'étiquette se cale à gauche"
    assert_includes label["class"], "items-start"
    assert_includes label["style"], "left: #{p}%"
    assert_equal 1, label.css("span.w-px").size, "et un trait la relie à son point"

    @selected_list.recordable.update!(hill_position: 90)
    get todoset_path(@set, ancienne: 1)
    label = css_select("[data-hill-pager-target=dotLabel]").first
    assert_includes label["class"], "-translate-x-full",
      "près du bord DROIT, elle se cale à droite — sinon elle sortirait du cadre"
    assert_includes label["class"], "items-end"
    assert_includes label["style"], "left: 90%"

    @selected_list.recordable.update!(hill_position: 50)
    get todoset_path(@set, ancienne: 1)
    label = css_select("[data-hill-pager-target=dotLabel]").first
    assert_includes label["class"], "-translate-x-1/2", "au milieu, elle est centrée sur son point"
    assert_includes label["class"], "items-center"
  end
end

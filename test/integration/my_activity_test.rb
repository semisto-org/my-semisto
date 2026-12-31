require "test_helper"

# #742 — « Mon activité » : le tray de la My Bar et sa page complète.
#
# Le moteur existait (Event.visible_to honore l'accès projet en SQL, ActivityDays
# porte jours/silences/repli). Ce qui manquait : borner le fil à MOI, le présenter
# au registre du relevé du 19/08, et réconcilier le menu avatar — dont l'entrée
# « Mon activité » pointait le fil du HUB ENTIER, un libellé qui ment.
class MyActivityTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                               recordable: Todo.new, title: "Trier les graines")
    Event.delete_all # on part d'un fil propre : les installations en ont semé
  end

  def evenement(actor:, target:, action: "created", at: Time.current, details: {})
    Event.create!(bucket: target.bucket, target: target, actor: actor, action: action, details: details, created_at: at)
  end

  # ── Le périmètre : MOI, mon hub, mes projets accessibles ───────────────
  test "le fil ne montre QUE mes événements" do
    evenement(actor: @user, target: @todo)
    evenement(actor: @other_one, target: @list)
    get my_activity_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-activity-entry]", 1
    assert_match "Trier les graines", response.body
    assert_no_match(/Semis</, response.body)
  end

  test "rien d'un projet invite_only dont je ne suis pas membre" do
    # `visible_to` ouvre TOUT à un admin de hub, par conception (ISC-179/180) —
    # et `users(:one)` en est un. La règle qu'on éprouve ici est celle d'un
    # MEMBRE ordinaire : c'est lui qui ne doit rien voir du projet fermé.
    Membership.find_by(user: @user, hub: @hub).update_column(:role, "member")
    closed = Project.create!(hub: @hub, name: "Fermé", kind: "circle", creator: @other_one, access: "invite_only")
    closed.project_memberships.find_or_create_by!(user: @other_one)
    # #1170 — le décor est posé par @autre, qui est membre du projet fermé : la
    # garde du modèle refuserait cette écriture à l'utilisateur connecté, qui ne
    # l'est pas (c'est tout le sujet du test).
    set, secret = write_as(@other_one) do
      s = closed.install_tool!(kind: "todoset", name: "Feina", creator: @other_one).root_recording
      [ s, Recording.compose!(bucket: closed, creator: @other_one, parent: s,
                              recordable: Todolist.new, title: "Secret défense") ]
    end
    # Un événement dont JE suis l'acteur, dans un projet que je ne peux plus voir
    # (j'en ai été retiré) : `visible_to` prime sur `actor`.
    evenement(actor: @user, target: secret)
    get my_activity_path(ancienne: 1)
    assert_response :success
    assert_no_match(/Secret défense/, response.body)
    assert_select "[data-testid=my-activity-entry]", 0
  end

  test "rien d'un AUTRE hub" do
    other_hub = hubs(:catalunya)
    Membership.find_or_create_by!(user: @user, hub: other_hub) { |m| m.role = "member" }
    cat_project = Project.create!(hub: other_hub, name: "Cat", kind: "circle", creator: @user, access: "all_access")
    set = cat_project.install_tool!(kind: "todoset", name: "Feina", creator: @user).root_recording
    elsewhere = Recording.compose!(bucket: cat_project, creator: @user, parent: set,
                                  recordable: Todolist.new, title: "Llista catalana")
    evenement(actor: @user, target: elsewhere)
    get my_activity_path(ancienne: 1)
    assert_no_match(/Llista catalana/, response.body)
  end

  # ── Le filtre texte ────────────────────────────────────────────────────
  test "« Filtrer… » réduit le fil sur le titre de l'objet et le nom du projet" do
    other_list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                     recordable: Todolist.new, title: "Plantation")
    evenement(actor: @user, target: @todo)
    evenement(actor: @user, target: other_list)

    get my_activity_path(ancienne: 1, q: "Plantation")
    assert_match "Plantation", response.body
    assert_no_match(/Trier les graines/, response.body)

    # Le nom du projet marche aussi — c'est ce qui est écrit sur la ligne.
    get my_activity_path(ancienne: 1, q: "Chantier")
    assert_select "[data-testid=my-activity-entry]", 2
  end

  # ── Les marqueurs de silence ───────────────────────────────────────────
  test "le silence entre deux jours est écrit" do
    evenement(actor: @user, target: @todo, at: 1.hour.ago)
    evenement(actor: @user, target: @list, at: 14.days.ago)
    get my_activity_path(ancienne: 1)
    assert_select "[data-testid=my-activity-silence]"
    assert_match(/Aucune activité pendant/, response.body)
  end

  # ── Les extraits ───────────────────────────────────────────────────────
  test "l'extrait d'un commentaire montre son corps sous la phrase" do
    Event.delete_all
    @todo.comment!(creator: @user, body: "<div>Il faut trier avant la pluie de jeudi</div>")
    get my_activity_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-activity-excerpt]"
    assert_match "Il faut trier avant la pluie de jeudi", response.body
  end

  # Sentry TERRANOVA-2026-11 — les notes d'une tâche sont un ActionText : l'extrait
  # les tronquait comme une chaîne, et le panneau de la My Bar tombait en 500
  # (« Content missing » dans la frame) dès qu'une tâche créée portait des notes.
  test "une tâche créée avec des notes riches donne un extrait, pas un 500" do
    @todo.recordable.update!(notes: "<div>Semer <strong>avant</strong> la lune montante</div>")
    evenement(actor: @user, target: @todo)
    [ my_activity_path(ancienne: 1), my_activity_tray_path ].each do |path|
      get path
      assert_response :success
      assert_select "[data-testid=my-activity-excerpt]", text: "Semer avant la lune montante"
    end
  end

  test "un geste sans contenu n'invente pas d'extrait" do
    evenement(actor: @user, target: @todo, action: "completed")
    get my_activity_path(ancienne: 1)
    assert_select "[data-testid=my-activity-entry]", 1
    assert_select "[data-testid=my-activity-excerpt]", 0
  end

  # ── La fournée ─────────────────────────────────────────────────────────
  # Les fournées et le résumé se rangent par JOUR, à l'heure de Bruxelles : des
  # événements posés « il y a 10, 9, 8 minutes » juste après minuit tombent sur
  # deux jours (vu en CI à 23:08 UTC). On se place donc en plein jour, demain
  # (plus tard que tout ce que le setup a créé).
  def in_broad_daylight = travel_to(Time.zone.tomorrow.in_time_zone.change(hour: 12))

  test "des créations consécutives se replient en une fournée qui liste ses éléments" do
    in_broad_daylight
    three = 3.times.map do |i|
      r = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                             recordable: Todo.new, title: "Tâche #{i}")
      Event.delete_all
      r
    end
    Event.delete_all
    three.each_with_index { |r, i| evenement(actor: @user, target: r, at: (10 - i).minutes.ago) }

    get my_activity_path(ancienne: 1)
    assert_response :success
    # UNE entrée pour les trois, et la liste dessous.
    assert_select "[data-testid=my-activity-entry]", 1
    assert_select "[data-testid=my-activity-batch]"
    assert_select "[data-testid=my-activity-batch-item]", 3
    assert_match "3 éléments", response.body
  end

  # #1030 — la FOURNÉE est propre à « Mon activité ». L'écran du hub ne la rend
  # pas : il ne rend plus de frise du tout, seulement le résumé — et un résumé
  # groupe par projet, pas par geste.
  test "l'écran Activité du HUB ne replie pas les fournées — il rend le résumé" do
    in_broad_daylight
    three = 3.times.map do |i|
      Recording.compose!(bucket: @project, creator: @user, parent: @list, recordable: Todo.new, title: "T#{i}")
    end
    Event.delete_all
    three.each_with_index { |r, i| evenement(actor: @user, target: r, at: (10 - i).minutes.ago) }
    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=my-activity-batch]", 0
    assert_select "[data-testid=activity-wrapup]", 1
  end

  # #1030 — la non-régression qui compte : « Mon activité » GARDE sa frise. Le
  # moteur (`ActivityDays`) est partagé avec l'écran du hub, qui vient de perdre
  # la sienne ; c'est exactement le genre de retrait qui emporte le voisin.
  test "« Mon activité » garde sa frise, elle" do
    evenement(actor: @user, target: @todo)

    get my_activity_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-activity-timeline]", 1
    assert_select "[data-testid=my-activity-entry]", minimum: 1
    assert_select "[data-testid=my-activity-day-badge]", minimum: 1
  end

  # ── Le tray ────────────────────────────────────────────────────────────
  test "le tray rend la même frise, son filtre et son « Voir tout »" do
    evenement(actor: @user, target: @todo)
    get my_activity_tray_path
    assert_response :success
    assert_select "turbo-frame#tray-my-activity"
    assert_select "[data-testid=my-activity-timeline]"
    assert_select "[data-testid=my-activity-filter]"
    assert_select "[data-testid=tray-see-all]"
    assert_equal my_activity_path, css_select("[data-testid=tray-see-all]").sole["href"]
  end

  test "le tray filtre lui aussi, sans réécrire la barre d'adresse" do
    other = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Plantation")
    Event.delete_all
    evenement(actor: @user, target: @todo)
    evenement(actor: @user, target: other)
    get my_activity_tray_path(q: "Plantation")
    assert_response :success
    assert_match "Plantation", response.body
    assert_no_match(/Trier les graines/, response.body)
    # Le panneau est un FRAGMENT : pousser son URL rendrait, au rechargement, une
    # page nue. Le filtre reste vivant, il ne navigue pas.
    # `_list_filter` pose son testid sur le CHAMP ; le contrat qu'on lit est
    # celui du formulaire qui le porte.
    form = css_select("form").find { |f| f.css("[data-testid=my-activity-filter]").any? }
    assert_equal "tray-my-activity", form["data-turbo-frame"]
    assert_nil form["data-turbo-action"]
  end

  test "le tray vide le dit" do
    get my_activity_tray_path
    assert_select "[data-testid=tray-empty]"
  end

  # ── La réconciliation du menu avatar ───────────────────────────────────
  test "« Mon activité » du menu avatar et « Voir tout » mènent à la MÊME page" do
    get root_path(ancienne: 1)
    assert_response :success
    links = css_select("footer a").map { |a| a["href"] }
    assert_includes links, my_activity_path
    # Le tray est bien dans la barre, à sa place.
    assert_select "[data-testid=tray-toggle-my-activity]"
    # Et l'écran Activité du hub existe toujours, inchangé.
    get activity_feed_path
    assert_response :success
  end
end

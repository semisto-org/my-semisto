require "test_helper"

# Mes tâches et « Ce que j'ai confié » redirigent vers l'écran React (`/app/taches`). Ce que ce banc gèle, en plus
# du parcours de `redirections_react_test.rb` :
#   · le compte rendu d'un geste v1 (`flash[:task_moved]`, `flash[:notice]` d'une création rapide) traverse la
#     redirection et se lit dans la page de l'app, une seule fois ;
#   · le filtre emporté est borné (texte court, jamais un tableau forgé) ;
#   · `?ancienne=1` garde la page v1, et ses liens la gardent d'un clic à l'autre ;
#   · la porte « Voir le message » d'un rappel gardé de côté : mon message, dans mon hub, sinon 404.
class RedirectionsReactTachesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
    sign_in_as @user
    post switch_hub_path(@hub)

    @projet = Project.create!(hub: @hub, name: "Verger nord", kind: "circle", creator: @user, access: "invite_only")
    @projet.project_memberships.create!(user: @user)
    set = @projet.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @semis = Recording.compose!(bucket: @projet, creator: @user, parent: set, recordable: Todolist.new, title: "Semis")
    @plantation = Recording.compose!(bucket: @projet, creator: @user, parent: set, recordable: Todolist.new, title: "Plantation")
    @tache = TodoComposer.add!(@semis, creator: @user, attrs: { title: "Commander les graines", assignee_ids: [ @user.id ] })
  end

  teardown { Current.user = nil }

  def lire_la_page_de_l_app
    html_avant = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    yield
  ensure
    SpaController.html_path = html_avant
  end

  def meta(nom) = Nokogiri::HTML(response.body).at_css(%(meta[name="#{nom}"]))&.[]("content")

  test "déplacer une tâche depuis la page : le compte rendu traverse la redirection et se lit dans l'app, une seule fois" do
    lire_la_page_de_l_app do
      patch move_my_task_path(@tache), params: { destination: "list:#{@plantation.id}" }
      assert_redirected_to my_tasks_path
      assert_equal @plantation, @tache.reload.parent
      texte = flash[:task_moved]["text"]
      assert_match(/Verger nord › Plantation/, texte)

      follow_redirect!
      assert_redirected_to "/app/taches?groupe=projet&vue=toutes"
      follow_redirect!
      assert_response :success
      assert_equal texte, meta("flash-notice")
      assert_nil meta("flash-alert")

      get "/app/taches"
      assert_nil meta("flash-notice"), "le message ne se redit pas"
    end
  end

  test "un déplacement refusé traverse la redirection comme une alerte, et ne bouge rien" do
    lire_la_page_de_l_app do
      patch move_my_task_path(@tache), params: { destination: "list:0" }
      assert_equal @semis, @tache.reload.parent
      refus = flash[:task_moved]["text"]
      follow_redirect!
      follow_redirect!
      assert_equal refus, meta("flash-alert")
      assert_nil meta("flash-notice")
    end
  end

  test "ranger un rappel depuis la page : le compte rendu passe aussi" do
    rappel = PersonalReminder.create!(user: @user, hub: @hub, title: "Appeler le pépiniériste")
    lire_la_page_de_l_app do
      patch move_personal_reminder_path(rappel), params: { destination: "list:#{@semis.id}" }
      texte = flash[:task_moved]["text"]
      assert_match(/Rappel rangé dans « Verger nord › Semis »/, texte)
      follow_redirect!
      follow_redirect!
      assert_equal texte, meta("flash-notice")
    end
  end

  test "la création rapide depuis la page : le message de la v1 passe à l'écran React" do
    lire_la_page_de_l_app do
      post create_my_task_path, params: { quick_task: { title: "Arroser", destination: "reminder" } }
      message = flash[:notice]
      assert_predicate message, :present?
      follow_redirect!
      assert_redirected_to "/app/taches?groupe=projet&vue=toutes"
      follow_redirect!
      assert_equal message, meta("flash-notice")
    end
  end

  test "le filtre emporté est un texte court : forgé en tableau, vide ou démesuré, il tombe ou se borne" do
    get my_tasks_path(q: [ "a" ])
    assert_redirected_to "/app/taches?groupe=projet&vue=toutes"
    get my_tasks_path(q: "   ")
    assert_redirected_to "/app/taches?groupe=projet&vue=toutes"
    get my_assigned_tasks_path(q: { x: "y" })
    assert_redirected_to "/app/taches?vue=confiees"
    get my_tasks_path(q: "x" * 400)
    assert_redirected_to "/app/taches?groupe=projet&q=#{'x' * 100}&vue=toutes"
    get my_tasks_path(completed: "oui")
    assert_redirected_to "/app/taches?groupe=projet&vue=toutes"
  end

  test "?ancienne=1 garde la page v1, et ses onglets, son filtre et son dépliant la gardent aussi" do
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-tab-assigned][href=?]", my_assigned_tasks_path(ancienne: 1)
    # Le testid est sur le champ de recherche : `ancienne` doit être un champ caché du MÊME formulaire.
    formulaire = css_select("[data-testid=my-tasks-filter]").first.ancestors("form").first
    assert formulaire.at_css("input[type=hidden][name=ancienne][value='1']"), "le filtre perd `ancienne` : le premier filtrage quitterait la v1"
    assert_select "[data-testid=my-tasks-show-completed][href=?]", my_tasks_path(ancienne: 1, completed: "1")

    get my_assigned_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-tab-mine][href=?]", my_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-show-completed][href=?]", my_assigned_tasks_path(ancienne: 1, completed: "1")
  end

  test "la page v1 servie sans `ancienne` (prise d'identité) ne porte pas le paramètre dans ses liens" do
    @user.update!(superadmin: true)
    post network_impersonations_path, params: { user_id: @autre.id, hub_id: @hub.id }
    get my_tasks_path
    assert_response :success
    assert_select "[data-testid=my-tasks-tab-assigned][href=?]", my_assigned_tasks_path
  end

  test "la popup et ses gestes ne redirigent jamais" do
    get my_tasks_popup_path
    assert_response :success
    get my_tasks_popup_path(tab: "assigned")
    assert_response :success
    patch toggle_up_next_path(@tache), params: { popup: "1" }
    assert_redirected_to my_tasks_popup_path
  end

  # ── « Voir le message » ────────────────────────────────────────────────────

  def garde_de(user, hub)
    projet = Project.create!(hub: hub, name: "Salon #{hub.id}", kind: "circle", creator: user)
    projet.project_memberships.create!(user: user)
    salon = projet.install_tool!(kind: "campfire", name: "Chat", creator: user).root_recording
    ligne = salon.recordable.lines.create!(creator: user, body: "Peux-tu commander les poiriers ?")
    SavedMessage.keep!(user, hub, ligne)
  end

  test "la porte « Voir le message » pose le hub de la garde puis mène au canal ; celle d'un autre répond 404" do
    ailleurs = garde_de(@user, @ailleurs)
    assert @user.memberships.exists?(hub: @ailleurs), "le décor : je suis membre des deux hubs"
    get "/ouvrir/message_garde/#{ailleurs.id}"
    assert_redirected_to saved_message_path(ailleurs)
    assert_equal @ailleurs.id, session[:hub_id]

    sienne = garde_de(@autre, @hub)
    get "/ouvrir/message_garde/#{sienne.id}"
    assert_response :not_found

    get "/ouvrir/message_garde/0"
    assert_response :not_found
  end

  test "la porte « Voir le message » refuse un hub dont je ne suis plus membre" do
    ailleurs = garde_de(@user, @ailleurs)
    @user.memberships.where(hub: @ailleurs).delete_all
    get "/ouvrir/message_garde/#{ailleurs.id}"
    assert_response :not_found
  end
end

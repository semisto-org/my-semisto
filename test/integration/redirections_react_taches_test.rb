require "test_helper"

# Mes tâches et « Ce que j'ai confié » redirigent vers l'écran React (`/app/my/tasks`). Ce que ce banc gèle, en plus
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
    html_before = SpaController.html_path
    SpaController.html_path = file_fixture("spa.html")
    yield
  ensure
    SpaController.html_path = html_before
  end

  def meta(name) = Nokogiri::HTML(response.body).at_css(%(meta[name="#{name}"]))&.[]("content")

  test "déplacer une tâche depuis la page : le compte rendu traverse la redirection et se lit dans l'app, une seule fois" do
    lire_la_page_de_l_app do
      patch move_my_task_path(@tache), params: { destination: "list:#{@plantation.id}" }
      assert_redirected_to my_tasks_path
      assert_equal @plantation, @tache.reload.parent
      text = flash[:task_moved]["text"]
      assert_match(/Verger nord › Plantation/, text)

      follow_redirect!
      assert_redirected_to "/app/my/tasks?group=project&view=all"
      follow_redirect!
      assert_response :success
      assert_equal text, meta("flash-notice")
      assert_nil meta("flash-alert")

      get "/app/my/tasks"
      assert_nil meta("flash-notice"), "le message ne se redit pas"
    end
  end

  test "un déplacement refusé traverse la redirection comme une alerte, et ne bouge rien" do
    lire_la_page_de_l_app do
      patch move_my_task_path(@tache), params: { destination: "list:0" }
      assert_equal @semis, @tache.reload.parent
      refusal = flash[:task_moved]["text"]
      follow_redirect!
      follow_redirect!
      assert_equal refusal, meta("flash-alert")
      assert_nil meta("flash-notice")
    end
  end

  test "ranger un rappel depuis la page : le compte rendu passe aussi" do
    reminder = PersonalReminder.create!(user: @user, hub: @hub, title: "Appeler le pépiniériste")
    lire_la_page_de_l_app do
      patch move_personal_reminder_path(reminder), params: { destination: "list:#{@semis.id}" }
      text = flash[:task_moved]["text"]
      assert_match(/Rappel rangé dans « Verger nord › Semis »/, text)
      follow_redirect!
      follow_redirect!
      assert_equal text, meta("flash-notice")
    end
  end

  test "la création rapide depuis la page : le message de la v1 passe à l'écran React" do
    lire_la_page_de_l_app do
      post create_my_task_path, params: { quick_task: { title: "Arroser", destination: "reminder" } }
      message = flash[:notice]
      assert_predicate message, :present?
      follow_redirect!
      assert_redirected_to "/app/my/tasks?group=project&view=all"
      follow_redirect!
      assert_equal message, meta("flash-notice")
    end
  end

  test "le filtre emporté est un texte court : forgé en tableau, vide ou démesuré, il tombe ou se borne" do
    get my_tasks_path(q: [ "a" ])
    assert_redirected_to "/app/my/tasks?group=project&view=all"
    get my_tasks_path(q: "   ")
    assert_redirected_to "/app/my/tasks?group=project&view=all"
    get my_assigned_tasks_path(q: { x: "y" })
    assert_redirected_to "/app/my/tasks?view=delegated"
    get my_tasks_path(q: "x" * 400)
    assert_redirected_to "/app/my/tasks?group=project&q=#{'x' * 100}&view=all"
    get my_tasks_path(completed: "oui")
    assert_redirected_to "/app/my/tasks?group=project&view=all"
  end

  test "?ancienne=1 garde la page v1, et ses onglets, son filtre et son dépliant la gardent aussi" do
    get my_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-tab-assigned][href=?]", my_assigned_tasks_path(ancienne: 1)
    # Le testid est sur le champ de recherche : `ancienne` doit être un champ caché du MÊME formulaire.
    form = css_select("[data-testid=my-tasks-filter]").first.ancestors("form").first
    assert form.at_css("input[type=hidden][name=ancienne][value='1']"), "le filtre perd `ancienne` : le premier filtrage quitterait la v1"
    assert_select "[data-testid=my-tasks-show-completed][href=?]", my_tasks_path(ancienne: 1, completed: "1")

    get my_assigned_tasks_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=my-tasks-tab-mine][href=?]", my_tasks_path(ancienne: 1)
    assert_select "[data-testid=assigned-show-completed][href=?]", my_assigned_tasks_path(ancienne: 1, completed: "1")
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
    project = Project.create!(hub: hub, name: "Salon #{hub.id}", kind: "circle", creator: user)
    project.project_memberships.create!(user: user)
    channel = project.install_tool!(kind: "campfire", name: "Chat", creator: user).root_recording
    row = channel.recordable.lines.create!(creator: user, body: "Peux-tu commander les poiriers ?")
    SavedMessage.keep!(user, hub, row)
  end

  test "la porte « Voir le message » pose le hub de la garde puis mène au canal ; celle d'un autre répond 404" do
    elsewhere = garde_de(@user, @ailleurs)
    assert @user.memberships.exists?(hub: @ailleurs), "le décor : je suis membre des deux hubs"
    get "/open/saved_message/#{elsewhere.id}"
    assert_redirected_to saved_message_path(elsewhere)
    assert_equal @ailleurs.id, session[:hub_id]

    own = garde_de(@autre, @hub)
    get "/open/saved_message/#{own.id}"
    assert_response :not_found

    get "/open/saved_message/0"
    assert_response :not_found
  end

  test "la porte « Voir le message » refuse un hub dont je ne suis plus membre" do
    elsewhere = garde_de(@user, @ailleurs)
    @user.memberships.where(hub: @ailleurs).delete_all
    get "/open/saved_message/#{elsewhere.id}"
    assert_response :not_found
  end
end

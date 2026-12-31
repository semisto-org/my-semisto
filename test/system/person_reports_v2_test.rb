require "application_system_test_case"

# v2, les deux rapports d'une personne dans un vrai navigateur : « Ce que X a
# fait récemment » (`/app/people/:id/activity`, la v1 reports#person_activity)
# et « Les tâches de X » (`/app/people/:id/tasks`, la v1
# reports#person_assignments). On passe de l'un à l'autre, le filtre de
# l'activité garde le hub, la période (7, 30, 90 jours) filtre côté serveur, et aucun des deux ne déborde à 1280, 390 ou 320 px.
class PersonReportsV2Test < ApplicationSystemTestCase
  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    Current.set(user: @other_one, hub: @hub) do
      @project = Project.create!(hub: @hub, name: "Verger des Sources, forêt comestible du plateau", kind: "circle", creator: @other_one)
      [ @me, @other_one ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
      table = @project.install_tool!(kind: "message_board", creator: @other_one).root_recording
      Event.where(bucket: @project).delete_all
      [ [ "Plan de taille des pommiers hautes tiges", 2.hours ], [ "Haie fruitière", 20.days ] ].each do |title, it_y_a|
        r = Recording.compose!(bucket: @project, creator: @other_one, parent: table, recordable: Message.new(body: "Texte."), title: title)
        Event.where(target: r).delete_all
        Event.create!(bucket: @project, target: r, actor: @other_one, action: "created", details: {}).update_columns(created_at: it_y_a.ago)
      end
      todoset = @project.install_tool!(kind: "todoset", creator: @other_one).root_recording
      list = Recording.compose!(bucket: @project, creator: @other_one, parent: todoset, recordable: Todolist.new, title: "Plantation")
      @todo = Recording.compose!(bucket: @project, creator: @other_one, parent: list,
                                 recordable: Todo.new(due_on: Date.current - 2), title: "Tailler les groseilliers avant la montée de sève")
      @todo.recordable.assignees << @other_one
    end
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  # Le setter natif puis « input » : React ne voit pas une valeur posée par Capybara.
  def write_in_react(selector, text)
    page.execute_script(<<~JS, find(selector), text)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de l'activité de la personne à ses tâches, et retour ; le filtre garde le hub" do
    sign_in_as @me
    switched_to_hub!
    name = @other_one.display_name
    visit "/app/people/#{@other_one.id}/activity?hub=#{@hub.id}"
    assert_selector "h1", text: "Ce que #{name} a fait récemment", wait: SERVER_WAIT
    assert_selector "[data-testid=mon-activite-entree]", count: 2

    # La période de la v1 : 30 jours par défaut ; sur 7 jours, la haie d'il y a 20 jours sort du fil.
    js_click("[data-testid=activite-periode] label", text: "7 jours")
    assert_selector "[data-testid=mon-activite-entree]", count: 1, wait: SERVER_WAIT
    assert_current_path(/days=7/)
    js_click("[data-testid=activite-periode] label", text: "30 jours")
    assert_selector "[data-testid=mon-activite-entree]", count: 2, wait: SERVER_WAIT

    write_in_react("[data-testid=mon-activite-filtre]", "Haie")
    assert_selector "[data-testid=mon-activite-entree]", count: 1, wait: SERVER_WAIT
    assert_current_path(/hub=#{@hub.id}/)
    assert_current_path(/q=Haie/)

    js_click("[data-testid=activite-personne-taches]")
    assert_selector "h1", text: "Les tâches de #{name}", wait: SERVER_WAIT
    within("[data-testid=taches-personne-item]") do
      assert_selector "a[href='/app/projects/#{@project.id}/todos/#{@todo.id}']", text: "Tailler les groseilliers"
      assert_selector "[data-testid=taches-personne-echeance]", text: "En retard"
    end

    js_click("[data-testid=taches-personne-activite]")
    assert_selector "h1", text: "Ce que #{name} a fait récemment", wait: SERVER_WAIT
  end

  test "ni l'activité ni les tâches ne débordent à 1280, 390 et 320 px" do
    sign_in_as @me
    switched_to_hub!
    [ 1280, 390, 320 ].each do |width|
      on_mobile(largeur: width, hauteur: 900) do
        visit "/app/people/#{@other_one.id}/activity?hub=#{@hub.id}"
        assert_selector "[data-testid=mon-activite-entree]", count: 2, wait: SERVER_WAIT
        assert_not overflows?, "l'activité déborde à #{width} px"
        screenshot_fullpage "personne-activite-#{width}"
        visit "/app/people/#{@other_one.id}/tasks?hub=#{@hub.id}"
        assert_selector "[data-testid=taches-personne-item]", wait: SERVER_WAIT
        assert_not overflows?, "les tâches débordent à #{width} px"
        screenshot_fullpage "personne-taches-#{width}"
      end
    end
  end
end

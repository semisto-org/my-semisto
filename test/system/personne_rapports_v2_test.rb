require "application_system_test_case"

# v2, les deux rapports d'une personne dans un vrai navigateur : « Ce que X a
# fait récemment » (`/app/people/:id/activity`, la v1 reports#person_activity)
# et « Les tâches de X » (`/app/people/:id/tasks`, la v1
# reports#person_assignments). On passe de l'un à l'autre, le filtre de
# l'activité garde le hub, la période (7, 30, 90 jours) filtre côté serveur, et aucun des deux ne déborde à 1280, 390 ou 320 px.
class PersonneRapportsV2Test < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    Current.set(user: @autre, hub: @hub) do
      @projet = Project.create!(hub: @hub, name: "Verger des Sources, forêt comestible du plateau", kind: "circle", creator: @autre)
      [ @moi, @autre ].each { |u| @projet.project_memberships.find_or_create_by!(user: u) }
      tableau = @projet.install_tool!(kind: "message_board", creator: @autre).root_recording
      Event.where(bucket: @projet).delete_all
      [ [ "Plan de taille des pommiers hautes tiges", 2.hours ], [ "Haie fruitière", 20.days ] ].each do |titre, il_y_a|
        r = Recording.compose!(bucket: @projet, creator: @autre, parent: tableau, recordable: Message.new(body: "Texte."), title: titre)
        Event.where(target: r).delete_all
        Event.create!(bucket: @projet, target: r, actor: @autre, action: "created", details: {}).update_columns(created_at: il_y_a.ago)
      end
      todoset = @projet.install_tool!(kind: "todoset", creator: @autre).root_recording
      liste = Recording.compose!(bucket: @projet, creator: @autre, parent: todoset, recordable: Todolist.new, title: "Plantation")
      @todo = Recording.compose!(bucket: @projet, creator: @autre, parent: liste,
                                 recordable: Todo.new(due_on: Date.current - 2), title: "Tailler les groseilliers avant la montée de sève")
      @todo.recordable.assignees << @autre
    end
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  # Le setter natif puis « input » : React ne voit pas une valeur posée par Capybara.
  def ecrire_dans_react(selecteur, texte)
    page.execute_script(<<~JS, find(selecteur), texte)
      const [champ, valeur] = arguments
      const setter = Object.getOwnPropertyDescriptor(Object.getPrototypeOf(champ), "value").set
      setter.call(champ, valeur)
      champ.dispatchEvent(new Event("input", { bubbles: true }))
    JS
  end

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de l'activité de la personne à ses tâches, et retour ; le filtre garde le hub" do
    sign_in_as @moi
    bascule_sur_le_hub!
    nom = @autre.display_name
    visit "/app/people/#{@autre.id}/activity?hub=#{@hub.id}"
    assert_selector "h1", text: "Ce que #{nom} a fait récemment", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=mon-activite-entree]", count: 2

    # La période de la v1 : 30 jours par défaut ; sur 7 jours, la haie d'il y a 20 jours sort du fil.
    js_click("[data-testid=activite-periode] label", text: "7 jours")
    assert_selector "[data-testid=mon-activite-entree]", count: 1, wait: ATTENTE_SERVEUR
    assert_current_path(/days=7/)
    js_click("[data-testid=activite-periode] label", text: "30 jours")
    assert_selector "[data-testid=mon-activite-entree]", count: 2, wait: ATTENTE_SERVEUR

    ecrire_dans_react("[data-testid=mon-activite-filtre]", "Haie")
    assert_selector "[data-testid=mon-activite-entree]", count: 1, wait: ATTENTE_SERVEUR
    assert_current_path(/hub=#{@hub.id}/)
    assert_current_path(/q=Haie/)

    js_click("[data-testid=activite-personne-taches]")
    assert_selector "h1", text: "Les tâches de #{nom}", wait: ATTENTE_SERVEUR
    within("[data-testid=taches-personne-item]") do
      assert_selector "a[href='/app/projects/#{@projet.id}/todos/#{@todo.id}']", text: "Tailler les groseilliers"
      assert_selector "[data-testid=taches-personne-echeance]", text: "En retard"
    end

    js_click("[data-testid=taches-personne-activite]")
    assert_selector "h1", text: "Ce que #{nom} a fait récemment", wait: ATTENTE_SERVEUR
  end

  test "ni l'activité ni les tâches ne débordent à 1280, 390 et 320 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    [ 1280, 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 900) do
        visit "/app/people/#{@autre.id}/activity?hub=#{@hub.id}"
        assert_selector "[data-testid=mon-activite-entree]", count: 2, wait: ATTENTE_SERVEUR
        assert_not deborde?, "l'activité déborde à #{largeur} px"
        screenshot_fullpage "personne-activite-#{largeur}"
        visit "/app/people/#{@autre.id}/tasks?hub=#{@hub.id}"
        assert_selector "[data-testid=taches-personne-item]", wait: ATTENTE_SERVEUR
        assert_not deborde?, "les tâches débordent à #{largeur} px"
        screenshot_fullpage "personne-taches-#{largeur}"
      end
    end
  end
end

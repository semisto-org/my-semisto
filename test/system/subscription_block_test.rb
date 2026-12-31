require "application_system_test_case"

# #740 — le geste RÉEL au navigateur : ouvrir « Ajouter/retirer des personnes… »,
# abonner quelqu'un d'un clic, et basculer sa propre notification. Le contrat DOM
# est couvert par l'intégration ; ici on vérifie que le panneau s'ouvre vraiment
# et que le tour complet aboutit en base.
class SubscriptionBlockTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @other_one = User.create!(email_address: "voisine@example.com", password: "password", full_name: "Voisine Dupont")
    Membership.create!(user: @other_one, hub: @hub, role: "member")
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                               recordable: Todo.new, title: "Trier les graines")
    @todo.subscribe!(@user)
    sign_in_as @user
  end

  # Le bloc vit au PIED de la page, sous le fil : hors de la fenêtre au
  # chargement, et la My Bar fixe le recouvre. `js_click` teste que l'élément
  # reçoit bien les clics à sa position — il faut donc l'amener à l'écran
  # d'abord, comme le ferait une vraie main.
  def scroll_and_click(selector)
    scroll_to find(selector), align: :center
    js_click selector
  end

  test "le bloc dit qui sera prévenu, et le panneau abonne une personne d'un clic" do
    visit todo_path(@todo, ancienne: 1)
    assert_selector "[data-testid=subscription-block]"
    assert_text "1 personne sera prévenue quand quelqu'un accomplira ou commentera cette tâche."
    screenshot_fullpage("740-bloc-abonnes")

    scroll_and_click "[data-testid=subscription-people-trigger]"
    assert_selector "[data-testid=subscription-people-panel]", visible: true
    # La ligne de la voisine est « off » : on la clique pour l'abonner.
    find("[data-testid=subscription-person][data-state=off]", text: @other_one.display_name).click
    assert_text "2 personnes seront prévenues quand quelqu'un accomplira ou commentera cette tâche."
    assert @todo.subscriptions.reload.exists?(user: @other_one)
    screenshot_fullpage("740-bloc-abonnes-apres")
  end

  test "« Ne pas me notifier » retire sa propre souscription et le bouton change de mot" do
    visit todo_path(@todo, ancienne: 1)
    assert_selector "[data-testid=subscription-self-toggle][data-state=on]"
    scroll_and_click "[data-testid=subscription-self-toggle]"
    assert_selector "[data-testid=subscription-self-toggle][data-state=off]"
    assert_not @todo.subscriptions.reload.exists?(user: @user)
    assert_text "Personne ne sera prévenu quand quelqu'un accomplira ou commentera cette tâche."
  end
end

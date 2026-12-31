require "test_helper"

# #740 — le bloc d'abonnés sous le fil de commentaires. Les `Subscription`
# pilotaient déjà tout le fan-out de `notify!` (ISC-44) et `comment!` abonnait
# l'auteur et les cités — mais rien ne les MONTRAIT ni ne les éditait. On était
# prévenu par un mécanisme invisible et non réglable.
#
# Zéro architecture parallèle : `SubscriptionsController` gagne un `user_id`
# gardé, et rien d'autre ne change côté notifications — la preuve tenue ici est
# qu'un abonné ajouté à la main reçoit la suite par le pipeline EXISTANT.
class SubscriptionBlockTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @user, access: "invite_only")
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                               recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @list,
                               recordable: Todo.new, title: "Trier les graines")
  end

  # ── La phrase, par type ────────────────────────────────────────────────
  test "la phrase d'une TÂCHE parle d'accomplir ; celle d'un message, non" do
    @todo.subscribe!(@user)
    get todo_path(@todo, ancienne: 1)
    assert_response :success
    sentence = css_select("[data-testid=subscription-sentence]").first.text
    assert_equal "1 personne sera prévenue quand quelqu'un accomplira ou commentera cette tâche.", sentence

    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    session = session_academy!(hub: @hub, user: @user)
    session.project_memberships.find_or_create_by!(user: @other_one)
    board = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: session, creator: @user, parent: board,
                                 recordable: Message.new, title: "Bonjour")
    message.subscribe!(@user)
    message.subscribe!(@other_one)
    get message_path(message)
    sentence = css_select("[data-testid=subscription-sentence]").first.text
    assert_equal "2 personnes seront prévenues quand quelqu'un commentera.", sentence
    assert_no_match(/accompli/, sentence)
  end

  test "sans aucun abonné, la phrase le dit — elle ne disparaît pas" do
    get todo_path(@todo, ancienne: 1)
    assert_response :success
    assert_equal "Personne ne sera prévenu quand quelqu'un accomplira ou commentera cette tâche.",
                 css_select("[data-testid=subscription-sentence]").first.text
    assert_select "[data-testid=subscription-avatars]", count: 0
  end

  # ── Ajouter / retirer un tiers ─────────────────────────────────────────
  test "un membre du projet abonne puis désabonne un TIERS" do
    post subscriptions_path(recording_id: @todo.id, user_id: @other_one.id)
    assert_response :redirect
    assert @todo.subscribed?(@other_one)

    delete subscription_path(@todo, user_id: @other_one.id)
    assert_response :redirect
    assert_not @todo.subscribed?(@other_one)
  end

  test "quelqu'un HORS du projet ne peut pas être abonné — 403, pièce fermée" do
    outside = User.create!(email_address: "dehors@example.com", password: "password", full_name: "Dehors")
    Membership.create!(user: outside, hub: @hub, role: "member")
    post subscriptions_path(recording_id: @todo.id, user_id: outside.id)
    assert_response :forbidden
    assert_not @todo.subscribed?(outside)
  end

  test "sur un projet all_access, tout le hub est abonnable" do
    @project.update!(access: "all_access")
    hubien = User.create!(email_address: "hubien@example.com", password: "password", full_name: "Hubien")
    Membership.create!(user: hubien, hub: @hub, role: "member")
    post subscriptions_path(recording_id: @todo.id, user_id: hubien.id)
    assert_response :redirect
    assert @todo.subscribed?(hubien)
  end

  test "un recording d'un AUTRE hub n'est pas trouvé" do
    other_hub = hubs(:catalunya)
    pau = User.create!(email_address: "pau-abo@example.cat", password: "password", full_name: "Pau")
    Membership.create!(user: pau, hub: other_hub, role: "member")
    cat_project = Project.create!(hub: other_hub, name: "Cat", kind: "circle", creator: pau)
    set_cat = cat_project.install_tool!(kind: "todoset", name: "Feina", creator: pau).root_recording
    post subscriptions_path(recording_id: set_cat.id, user_id: pau.id)
    assert_response :not_found
  end

  # ── Le toggle sur soi ──────────────────────────────────────────────────
  test "« Ne pas me notifier » retire SA propre souscription, et la repose" do
    @todo.subscribe!(@user)
    post subscriptions_path(recording_id: @todo.id)
    assert_not @todo.subscribed?(@user)
    post subscriptions_path(recording_id: @todo.id)
    assert @todo.subscribed?(@user)
  end

  # ── La preuve du bout en bout ──────────────────────────────────────────
  test "un abonné ajouté à la main reçoit la notification du commentaire suivant" do
    post subscriptions_path(recording_id: @todo.id, user_id: @other_one.id)
    assert @todo.subscribed?(@other_one)

    assert_difference -> { Notification.where(recipient: @other_one, recording: @todo, kind: "comment").count }, 1 do
      @todo.comment!(creator: @user, body: "<div>Un mot</div>")
    end
  end

  # ── Contrat DOM ────────────────────────────────────────────────────────
  test "contrat DOM : avatars, phrase, panneau des personnes, toggle sur soi" do
    @todo.subscribe!(@user)
    get todo_path(@todo, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=subscription-block]"
    assert_select "[data-testid=subscription-avatar]", count: 1
    assert_select "[data-testid=subscription-people-trigger]"
    # Le panneau ne propose QUE les humains du projet (pièce fermée) — Nova
    # n'est jamais proposé : elle ne lit aucune notification (parité API).
    rows = css_select("[data-testid=subscription-person]")
    assert_equal @project.mentionable_users.reject(&:ai?).count, rows.size
    # Celui qui est abonné porte l'état « on », les autres « off ».
    assert_equal 1, rows.count { |l| l["data-state"] == "on" }
    assert_select "[data-testid=subscription-self-toggle][data-state=on]"
  end

  test "le bloc se rend sur les autres écrans de la spine, pas seulement les tâches" do
    # Session Academy : la page v1 d'un document d'un projet ordinaire est celle de l'app React (#294).
    session = session_academy!(hub: @hub, user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: session, creator: @user, parent: vault,
                             recordable: Document.new, title: "Note")
    get document_path(doc)
    assert_response :success
    assert_select "[data-testid=subscription-block]"
    assert_select "[data-testid=subscription-people-trigger]"
  end
end

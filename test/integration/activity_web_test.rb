require "test_helper"

class ActivityWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  test "the activity feed lists recent events from the current hub" do
    post message_board_messages_path(@board), params: { message: { title: "Réunion lundi", body: "<div>RDV</div>" } }
    get activity_feed_path
    assert_response :success
    assert_match "Réunion lundi", response.body
    assert_match @user.display_name, response.body
    assert_match ApplicationController.helpers.avatar_bg(@user), response.body # événement avec avatar de l'acteur (design)
  end

  # 1160 — groupement par jour + filtre par projet (parité Basecamp).
  test "l'activité groupe par jour et expose un filtre par projet" do
    post message_board_messages_path(@board), params: { message: { title: "Réunion lundi", body: "<div>RDV</div>" } }

    # Un autre projet avec son propre événement.
    other = Project.create!(hub: @hub, name: "Autre cercle", kind: "circle", creator: @user)
    other.project_memberships.create!(user: @user)
    other_board = other.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(other_board), params: { message: { title: "Sujet B", body: "<div>x</div>" } }

    get activity_feed_path
    assert_response :success
    assert_select "[data-testid=activity-day]", { minimum: 1 } # groupé par jour
    assert_select "[data-testid=activity-project-select]", 1
    assert_match "Réunion lundi", response.body
    assert_match "Sujet B", response.body

    # Filtré sur le 1er projet : seul son événement.
    get activity_feed_path(project_id: @project.id)
    assert_response :success
    assert_match "Réunion lundi", response.body
    assert_no_match(/Sujet B/, response.body)
  end

  # Décision Michael 2026-07-27 — le fil d'activité honore l'ACCÈS PROJET : un
  # membre non-admin n'y voit pas passer l'activité d'un projet invite_only dont
  # il n'est pas membre.
  test "the feed hides events from a project the user cannot access" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update_column(:role, "member")
    other = User.create!(email_address: "autre-activite@terranova.test", password: "password-autre-1", full_name: "Autre")
    Membership.create!(user: other, hub: @hub, role: "member")

    secret = Project.create!(hub: @hub, name: "Projet confidentiel", kind: "circle", creator: other, access: "invite_only")
    secret.project_memberships.find_or_create_by!(user: other)
    # #1170 — le décor est écrit par son membre.
    ecrire_en_tant_que(other) do
      board = secret.install_tool!(kind: "message_board", name: "Annonces", creator: other).root_recording
      Recording.compose!(bucket: secret, creator: other, parent: board,
                         recordable: Message.new, title: "Secret bien gardé").record_event!(actor: other, action: "created")
    end

    get activity_feed_path

    assert_response :success
    assert_no_match "Secret bien gardé", response.body
    assert_no_match "Projet confidentiel", response.body
  end

  test "an admin still sees the whole hub" do
    Membership.find_or_create_by!(user: @user, hub: @hub).update!(role: "admin")
    other = User.create!(email_address: "autre-admin@terranova.test", password: "password-autre-2", full_name: "Autre")
    Membership.create!(user: other, hub: @hub, role: "member")
    secret = Project.create!(hub: @hub, name: "Projet confidentiel", kind: "circle", creator: other, access: "invite_only")
    board = secret.install_tool!(kind: "message_board", name: "Annonces", creator: other).root_recording
    Recording.compose!(bucket: secret, creator: other, parent: board,
                       recordable: Message.new, title: "Visible pour l admin").record_event!(actor: other, action: "created")

    get activity_feed_path

    assert_match "Visible pour l admin", response.body
  end
end

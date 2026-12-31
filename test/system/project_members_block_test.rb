require "application_system_test_case"

# #743 — la page projet au navigateur, avant/après : plus de bloc « Membres »
# dans le corps, et les avatars de la barre permanente qui mènent bien à
# « Qui participe ». Les captures de la PR viennent d'ici.
class ProjectMembersBlockTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @other_one = User.create!(email_address: "voisine@example.com", password: "password", full_name: "Voisine Dupont")
    Membership.create!(user: @other_one, hub: @hub, role: "member")
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
    sign_in_as @user
  end

  test "la page projet ne répète plus ses membres, et sa barre mène aux personnes" do
    visit project_path(@project, ancienne: 1)
    assert_no_selector "[data-testid=project-members]"
    assert_no_text "MEMBRES"
    screenshot_fullpage("743-projet-sans-bloc-membres")

    # L'écran « Personnes » est en React : l'adresse v1 y redirige (cf.
    # project_people_web_test) ; ici on épingle que la barre y mène.
    assert_selector "[data-testid=pt-project-people][href='#{project_people_path(@project)}']"
  end
end

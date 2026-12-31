require "test_helper"

# #743 — le bloc « MEMBRES » du corps de la page projet est retiré (relevé
# Michael 2026-08-19, capture « Abbaye de Leffe ») : la page montrait ses membres
# deux fois — les avatars de la barre permanente, puis des chips juste sous le
# titre.
#
# Ce que ce test tient, c'est la partie DIFFICILE de ce genre de suppression :
# le bloc n'était pas décoratif. Il portait la sourdine, « Pinguer » et le lien
# vers « Qui participe » — une page qui a DÉJÀ été orpheline une fois (feedback
# du 2026-07-06). Rien de tout cela ne doit disparaître avec lui.
class ProjectMembersBlockTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @other_one, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
  end

  test "la page projet ne montre plus ses membres une seconde fois" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    # Le bloc du corps et ses trois affordances ont quitté cet écran…
    assert_select "[data-testid=project-members]", 0
    assert_select "[data-testid=ping-from-project]", 0
    assert_select "[data-testid=project-people-link]", 0
    # …et le titre de section « Membres » avec eux.
    assert_select "h2", text: I18n.t("ui.membres"), count: 0
  end

  test "la barre permanente reste LE chemin vers « Qui participe »" do
    get project_path(@project, ancienne: 1)
    assert_response :success
    link = css_select("[data-testid=pt-project-people]").sole
    assert_equal project_people_path(@project), link["href"]
    # Les avatars y sont : c'est ce qui remplace le bloc retiré.
    assert link.css("img, span").any?, "la barre doit porter les avatars des membres"
  end
end

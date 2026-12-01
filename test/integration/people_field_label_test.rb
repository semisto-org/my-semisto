require "test_helper"

# Le libellé du champ « Inviter d'autres personnes » affichait l'email d'un
# candidat (Michael, 2026-10-27) : le lambda du partial `shared/_people_field`
# affectait une variable `label`, qui écrasait le local du même nom.
class PeopleFieldLabelTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "le libellé du champ reste le sien, pas le nom du dernier candidat" do
    get project_people_path(@project)
    assert_response :success

    assert_select "[data-testid=invite-people-field] label[for$='-input']",
                  text: I18n.t("ui.pp_people")
  end
end

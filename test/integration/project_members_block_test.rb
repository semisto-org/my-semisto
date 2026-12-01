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
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
  end

  test "la page projet ne montre plus ses membres une seconde fois" do
    get project_path(@project)
    assert_response :success
    # Le bloc du corps et ses trois affordances ont quitté cet écran…
    assert_select "[data-testid=project-members]", 0
    assert_select "[data-testid=ping-from-project]", 0
    assert_select "[data-testid=project-people-link]", 0
    # …et le titre de section « Membres » avec eux.
    assert_select "h2", text: I18n.t("ui.membres"), count: 0
  end

  test "la barre permanente reste LE chemin vers « Qui participe »" do
    get project_path(@project)
    assert_response :success
    lien = css_select("[data-testid=pt-project-people]").sole
    assert_equal project_people_path(@project), lien["href"]
    # Les avatars y sont : c'est ce qui remplace le bloc retiré.
    assert lien.css("img, span").any?, "la barre doit porter les avatars des membres"
  end

  test "la sourdine et « Pinguer » ont suivi sur la page « Qui participe »" do
    get project_people_path(@project)
    assert_response :success
    # Sur les AUTRES, jamais sur soi : on ne se met pas soi-même en sourdine et
    # on ne se pingue pas soi-même. (Nova est membre de tout projet — d'où le
    # compte dérivé plutôt qu'un littéral.)
    autres = @project.members.count - 1
    assert_operator autres, :>=, 2
    assert_select "[data-testid=mute-from-people]", autres
    assert_select "[data-testid=ping-from-project]", autres
  end

  test "la sourdine posée depuis « Qui participe » bascule pour de bon" do
    post mutes_path(muted_id: @autre.id)
    assert @user.reload.mutes?(@autre)
    get project_people_path(@project)
    # Une fois en sourdine, c'est le geste INVERSE qui est offert.
    assert_select "[data-testid=unmute-from-people]", 1
    assert_select "[data-testid=mute-from-people]", @project.members.count - 2
  end

  test "les intitulés de la sourdine sont en i18n, plus écrits en dur" do
    get project_people_path(@project)
    titres = css_select("[data-testid=mute-from-people]").map { |b| b["title"] }
    assert_includes titres, I18n.t("ui.pp_mute", name: @autre.display_name)
  end
end

require "application_system_test_case"

# #743 — la page projet au navigateur, avant/après : plus de bloc « Membres »
# dans le corps, et les avatars de la barre permanente qui mènent bien à
# « Qui participe ». Les captures de la PR viennent d'ici.
class ProjectMembersBlockTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = User.create!(email_address: "voisine@example.com", password: "password", full_name: "Voisine Dupont")
    Membership.create!(user: @autre, hub: @hub, role: "member")
    @project = Project.create!(hub: @hub, name: "Abbaye de Leffe", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @autre)
    sign_in_as @user
  end

  test "la page projet ne répète plus ses membres, et sa barre mène aux personnes" do
    visit project_path(@project)
    assert_no_selector "[data-testid=project-members]"
    assert_no_text "MEMBRES"
    screenshot_fullpage("743-projet-sans-bloc-membres")

    find("[data-testid=pt-project-people]").click
    assert_current_path project_people_path(@project)
    assert_selector "h1", text: "Qui participe à ce projet ?"
  end

  test "la sourdine se pose depuis « Qui participe » et le bouton change de sens" do
    visit project_people_path(@project)
    ligne = find("[data-testid=project-members]")
    assert ligne.has_selector?("[data-testid=mute-from-people]")
    assert ligne.has_selector?("[data-testid=ping-from-project]")
    screenshot_fullpage("743-qui-participe-gestes")

    # La sourdine de la voisine, désignée par son intitulé — il y a plusieurs
    # lignes (Nova est membre de tout projet).
    # `js_click` et non `.click` : un clic headless se perd par intermittence sur
    # ce projet (cf. `application_system_test_case`), et le bouton est un petit
    # glyphe de 15 px.
    js_click "[data-testid=mute-from-people][title='#{I18n.t("ui.pp_mute", name: @autre.display_name)}']"
    assert_selector "[data-testid=unmute-from-people][title='#{I18n.t("ui.pp_unmute", name: @autre.display_name)}']"
    assert @user.reload.mutes?(@autre)
  end
end

require "application_system_test_case"

# « Ne plus suivre ce fil » (2026-10-28), au navigateur : le bouton du panneau
# bascule, le bandeau le dit, et « Suivre le fil » revient en arrière.
class FilSuiviSystemTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(first_name: "Michael", last_name: "Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @autre = User.create!(email_address: "mohammad-fil@terranova.test", password: "password-fil-1234",
                          first_name: "Mohammad", last_name: "Nouri")
    Membership.create!(user: @autre, hub: @hub, role: "member")
    projet = Project.create!(hub: @hub, name: "Jardin-forêt d'Erpent", kind: "circle", creator: @user)
    [ @user, @autre ].each { |u| projet.project_memberships.find_or_create_by!(user: u) }
    outil = projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    lignes = @salon.recordable.lines
    @racine = lignes.create!(creator: @autre, rich_body: "<div>On plante les poiriers quand ?</div>")
    lignes.create!(creator: @user, rich_body: "<div>Jeudi matin ?</div>", thread_parent: @racine)
    lignes.create!(creator: @autre, rich_body: "<div>Jeudi 9 h, parfait.</div>", thread_parent: @racine)
  end

  test "ne plus suivre puis suivre de nouveau un fil" do
    sign_in_as @user
    visit messagerie_salon_fil_path(@salon, @racine)
    find("[data-testid=fil-suivi]", text: "Ne plus suivre").click
    assert_selector "[data-testid=fil-non-suivi]", text: "Tu ne suis plus ce fil"
    assert_selector "[data-testid=fil-suivi]", text: "Suivre le fil"
    page.save_screenshot(Rails.root.join("tmp", "screenshots", "fil-non-suivi-desktop.png").to_s)

    find("[data-testid=fil-suivi]", text: "Suivre le fil").click
    assert_no_selector "[data-testid=fil-non-suivi]"
    assert_selector "[data-testid=fil-suivi]", text: "Ne plus suivre"
  end
end

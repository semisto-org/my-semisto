require "application_system_test_case"

# #656 — capture pour la PR : l'écran « Personnes » d'un projet, dont le retrait
# d'une personne portait une suppression MUETTE. La confirmation elle-même est un
# dialogue natif du navigateur (Turbo) — impossible à capturer utilement ; ce
# qu'on montre, c'est la surface remise en conformité, et le test épingle
# l'attribut.
class DeleteConfirmationShotTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @project.project_memberships.create!(user: @autre)
  end

  test "l'écran Personnes d'un projet, retrait confirmé" do
    sign_in_as @user

    visit project_people_path(@project)
    assert_selector "[data-testid=project-members]"
    # TOUS les retraits confirment, pas seulement le premier : c'est la règle qui
    # est testée, pas un bouton.
    confirmations = all("[data-testid=remove-member]").map { |b| b.find(:xpath, "./ancestor::form[1]")["data-turbo-confirm"] }
    assert confirmations.any?, "l'écran doit offrir au moins un retrait"
    assert confirmations.all? { |t| t.to_s.start_with?("Retirer ") },
      "le retrait d'une personne annonce ce que ça coûte, il ne demande pas « es-tu sûr ? » — vu : #{confirmations.inspect}"
    assert_includes confirmations, I18n.t("ui.pp_remove_confirm", name: @autre.display_name)
    screenshot_fullpage("656-people-remove")
  end
end

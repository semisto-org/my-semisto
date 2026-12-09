require "application_system_test_case"

# #799 — un admin de hub peut SUPPRIMER la ligne d'un autre dans le Chat, mais
# pas la modifier. Le ··· doit le montrer exactement ainsi. Source de la capture.
class AdminDeletesChatLineTest < ApplicationSystemTestCase
  setup do
    @admin = users(:one)
    @admin.update!(full_name: "Michael Brasseur")
    # Le hub COURANT d'une session est la première appartenance de la personne —
    # `users(:one)` en a deux, donc on prend celle-là plutôt que de parier sur
    # wallonie, sinon le salon se crée dans un hub que la session n'ouvrira pas.
    @hub = @admin.memberships.order(:created_at, :id).first.hub
    @admin.memberships.find_by(hub: @hub).update!(role: "admin")
    @auteur = users(:two)
    @auteur.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @auteur, hub: @hub) { |m| m.role = "member" }

    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @admin)
    [ @admin, @auteur ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @campfire = @project.install_tool!(kind: "campfire", name: "Chat", creator: @admin).root_recording.recordable
    @ligne = @campfire.lines.create!(creator: @auteur, body: "Le code du coffre est 4712 — oups.")
    # Trois lignes APRÈS la cible : le ··· s'ouvre vers le bas, et sur la dernière
    # ligne d'un salon il passe sous le composer — la capture ne montrerait rien.
    [ "ah.", "je supprime ?", "oui, vas-y" ].each_with_index do |mot, i|
      @campfire.lines.create!(creator: (i.even? ? @admin : @auteur), body: mot)
    end
  end

  test "le ··· de la ligne d'un autre offre Supprimer à l'admin, pas Modifier" do
    sign_in_as @admin
    visit messagerie_salon_path(@campfire.recording)
    assert_text "Le code du coffre est 4712"

    # Le menu ne se découvre qu'au survol : on l'OUVRE, comme un vrai clic le fait.
    # Le ··· de la ligne CIBLE (la première), pas celui d'une autre.
    page.execute_script(<<~JS, @ligne.id)
      document.querySelector(`#campfire_line_${arguments[0]} [data-testid=campfire-line-menu]`).open = true
    JS
    assert_selector "#campfire_line_#{@ligne.id} [data-testid=campfire-line-delete]", visible: true
    assert_no_selector "#campfire_line_#{@ligne.id} [data-testid=campfire-line-edit-form]"
    screenshot_fullpage("799-admin-menu-supprimer")

    # La suppression EFFECTIVE n'est pas exercée ici : elle passe par une boîte
    # `window.confirm` que ce banc headless n'ouvre pas de façon fiable sur un
    # clic scripté (Selenium rejette toute boîte non gérée, et `accept_confirm`
    # ne la trouve pas). Elle est prouvée ailleurs, aux deux portes du serveur :
    # `campfire_web_test.rb` (route) et `api_search_chat_notifications_test.rb`
    # (API). Ce banc-ci répond à la question que seul un navigateur peut trancher :
    # ce que le ··· PROPOSE à un admin sur la ligne d'un autre.
    assert_selector "#campfire_line_#{@ligne.id} [data-testid=campfire-line-copy-link]", visible: true
  end
end

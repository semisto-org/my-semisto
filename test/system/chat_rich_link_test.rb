require "application_system_test_case"

# #1258 — LA PROMESSE RÉELLE DE L'ISSUE, constatée au navigateur : on clique un
# lien dans un salon, et LE FIL EST TOUJOURS LÀ.
#
# Le test d'intégration prouve les attributs ; celui-ci prouve la conséquence.
# Elle ne se déduit pas du HTML : c'est Turbo Drive qui décide d'intercepter ou
# non une visite, et la règle « un lien qui porte `target` sort de mon
# périmètre » est la sienne, pas la nôtre. On la CONSTATE.
#
# Le lien choisi est INTERNE, parce que c'est le cas où l'absence de `target`
# faisait le plus de dégâts : Turbo remplaçait le fil sans même un chargement de
# page, et la conversation disparaissait sous les doigts.
class ChatRichLinkTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @chat = @project.install_tool!(kind: "campfire", name: "Chat", creator: @user).root_recording
    @chat.recordable.lines.create!(
      creator: @user,
      rich_body: %(<div>le plan est ici : <a href="/projects/#{@project.id}">la page du projet</a></div>)
    )
  end

  test "cliquer un lien riche ouvre un onglet et LAISSE LE FIL EN PLACE" do
    sign_in_as @user
    visit messagerie_salon_path(@chat)
    assert_selector "[data-testid=campfire-line]", wait: ATTENTE_SERVEUR

    lien = find("[data-testid=campfire-line-body] a")

    assert_equal "_blank", lien[:target], "sans target, Turbo Drive emporterait le fil"
    assert_includes lien[:rel].to_s.split, "noopener"

    fenetres_avant = page.driver.browser.window_handles.size
    onglet = window_opened_by { lien.click }

    assert_equal fenetres_avant + 1, page.driver.browser.window_handles.size,
      "le clic doit ouvrir un onglet, pas naviguer"

    # LA promesse : la fenêtre d'origine n'a pas bougé, le fil est toujours à
    # l'écran, avec sa ligne.
    assert_selector "[data-testid=campfire-line]", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=campfire-line-body] a", text: "la page du projet"
    assert_match(/\/campfires\//, page.current_url, "le fil est resté l'écran courant")

    screenshot_responsive("chat-lien-riche")
  ensure
    onglet&.close
  end
end

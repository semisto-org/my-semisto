require "application_system_test_case"

# v2, les « Transferts d'e-mails » d'un projet dans un vrai navigateur : de la
# carte de l'outil sur l'accueil du projet à la boîte, puis au lecteur ; une
# réponse part à l'expéditeur (commentaire « reply » en base, e-mail envoyé) ;
# et ni la boîte ni le lecteur ne débordent à 1280, 390 ou 320 px.
class TransfersV2Test < ApplicationSystemTestCase
  setup do
    @me = users(:one)
    @hub = hubs(:wallonie)
    Current.set(user: @me, hub: @hub) do
      @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
      @project.project_memberships.find_or_create_by!(user: @me)
      @inbox = @project.install_tool!(kind: "inbox", name: "Transferts d'e-mails", creator: @me).root_recording
      @forward = Recording.compose!(
        bucket: @project, creator: @me, parent: @inbox,
        recordable: InboxForward.new(from_name: "Client Fictif", from_email: "client@exemple.org", subject: "Devis",
                                     message_id: "abc123@mail.exemple.org",
                                     body: "Bonjour, voici le devis de la haie fruitière pour la forêt comestible."),
        title: "Devis de la haie fruitière au titre assez long pour se couper à 320 px"
      )
    end
  end

  def switched_to_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT
  end

  # Le composeur est l'éditeur riche (contenteditable) : insertText émet l'input
  # que React lit. Une plage posée par l'API Selection, pas un clic, pour que la
  # frappe arrive même quand le document n'a pas le focus.
  def write_in_react(selector, text)
    page.execute_script(<<~JS, find(selector), text)
      const zone = arguments[0]
      zone.focus()
      const plage = document.createRange()
      plage.selectNodeContents(zone)
      const selection = window.getSelection()
      selection.removeAllRanges()
      selection.addRange(plage)
      document.execCommand("insertText", false, arguments[1])
    JS
  end

  def overflows? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de l'accueil du projet à la boîte, puis au lecteur ; la réponse part à l'expéditeur" do
    sign_in_as @me
    switched_to_hub!
    visit "/app/projects/#{@project.id}"
    js_click("a[href='/app/projects/#{@project.id}/inboxes/#{@inbox.id}']")
    assert_selector "h1", text: "Transferts d'e-mails", wait: SERVER_WAIT
    assert_selector "[data-testid=inbox-address]"
    assert_equal @inbox.recordable.inbound_address, find("[data-testid=inbox-address]").value

    js_click("a[href='/app/projects/#{@project.id}/forwards/#{@forward.id}']")
    assert_selector "h1", text: "Devis de la haie fruitière", wait: SERVER_WAIT
    assert_selector "[data-testid=forward-body]", text: "voici le devis"
    wait_for_database!("l'e-mail n'a pas été marqué lu") { @forward.reads.where(user: @me).exists? }

    js_click("[data-testid=comment-kind-reply] input")
    write_in_react("#nouveau-commentaire", "Voici le devis corrigé.")
    assert_selector "#nouveau-commentaire", text: "Voici le devis corrigé."
    js_click("button", text: "Envoyer la réponse")
    wait_for_database!("la réponse n'a pas été enregistrée") do
      @forward.comments.any? { |c| c.recordable.kind == "reply" }
    end
    assert_selector "li", text: "Envoyé par e-mail", wait: SERVER_WAIT
  end

  test "ni la boîte ni le lecteur ne débordent à 1280, 390 et 320 px" do
    sign_in_as @me
    switched_to_hub!
    [ 1280, 390, 320 ].each do |width|
      on_mobile(largeur: width, hauteur: 900) do
        visit "/app/projects/#{@project.id}/inboxes/#{@inbox.id}"
        assert_selector "h1", text: "Transferts d'e-mails", wait: SERVER_WAIT
        assert_not overflows?, "la boîte déborde à #{width} px"
        screenshot_fullpage "transferts-boite-#{width}"
        visit "/app/projects/#{@project.id}/forwards/#{@forward.id}"
        assert_selector "h1", text: "Devis de la haie fruitière", wait: SERVER_WAIT
        assert_not overflows?, "le lecteur déborde à #{width} px"
        screenshot_fullpage "transferts-lecteur-#{width}"
      end
    end
  end
end

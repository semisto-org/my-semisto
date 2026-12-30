require "application_system_test_case"

# v2, les « Transferts d'e-mails » d'un projet dans un vrai navigateur : de la
# carte de l'outil sur l'accueil du projet à la boîte, puis au lecteur ; une
# réponse part à l'expéditeur (commentaire « reply » en base, e-mail envoyé) ;
# et ni la boîte ni le lecteur ne débordent à 1280, 390 ou 320 px.
class TransfertsV2Test < ApplicationSystemTestCase
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    Current.set(user: @moi, hub: @hub) do
      @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
      @projet.project_memberships.find_or_create_by!(user: @moi)
      @inbox = @projet.install_tool!(kind: "inbox", name: "Transferts d'e-mails", creator: @moi).root_recording
      @forward = Recording.compose!(
        bucket: @projet, creator: @moi, parent: @inbox,
        recordable: InboxForward.new(from_name: "Client Fictif", from_email: "client@exemple.org", subject: "Devis",
                                     message_id: "abc123@mail.exemple.org",
                                     body: "Bonjour, voici le devis de la haie fruitière pour la forêt comestible."),
        title: "Devis de la haie fruitière au titre assez long pour se couper à 320 px"
      )
    end
  end

  def bascule_sur_le_hub!
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, wait: ATTENTE_SERVEUR
  end

  # Le composeur est l'éditeur riche (contenteditable) : insertText émet l'input
  # que React lit. Une plage posée par l'API Selection, pas un clic, pour que la
  # frappe arrive même quand le document n'a pas le focus.
  def ecrire_dans_react(selecteur, texte)
    page.execute_script(<<~JS, find(selecteur), texte)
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

  def deborde? = page.evaluate_script("document.documentElement.scrollWidth > document.documentElement.clientWidth")

  test "de l'accueil du projet à la boîte, puis au lecteur ; la réponse part à l'expéditeur" do
    sign_in_as @moi
    bascule_sur_le_hub!
    visit "/app/projects/#{@projet.id}"
    js_click("a[href='/app/projects/#{@projet.id}/inboxes/#{@inbox.id}']")
    assert_selector "h1", text: "Transferts d'e-mails", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=inbox-address]"
    assert_equal @inbox.recordable.inbound_address, find("[data-testid=inbox-address]").value

    js_click("a[href='/app/projects/#{@projet.id}/forwards/#{@forward.id}']")
    assert_selector "h1", text: "Devis de la haie fruitière", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=forward-body]", text: "voici le devis"
    attendre_en_base!("l'e-mail n'a pas été marqué lu") { @forward.reads.where(user: @moi).exists? }

    js_click("[data-testid=comment-kind-reply] input")
    ecrire_dans_react("#nouveau-commentaire", "Voici le devis corrigé.")
    assert_selector "#nouveau-commentaire", text: "Voici le devis corrigé."
    js_click("button", text: "Envoyer la réponse")
    attendre_en_base!("la réponse n'a pas été enregistrée") do
      @forward.comments.any? { |c| c.recordable.kind == "reply" }
    end
    assert_selector "li", text: "Envoyé par e-mail", wait: ATTENTE_SERVEUR
  end

  test "ni la boîte ni le lecteur ne débordent à 1280, 390 et 320 px" do
    sign_in_as @moi
    bascule_sur_le_hub!
    [ 1280, 390, 320 ].each do |largeur|
      en_mobile(largeur: largeur, hauteur: 900) do
        visit "/app/projects/#{@projet.id}/inboxes/#{@inbox.id}"
        assert_selector "h1", text: "Transferts d'e-mails", wait: ATTENTE_SERVEUR
        assert_not deborde?, "la boîte déborde à #{largeur} px"
        screenshot_fullpage "transferts-boite-#{largeur}"
        visit "/app/projects/#{@projet.id}/forwards/#{@forward.id}"
        assert_selector "h1", text: "Devis de la haie fruitière", wait: ATTENTE_SERVEUR
        assert_not deborde?, "le lecteur déborde à #{largeur} px"
        screenshot_fullpage "transferts-lecteur-#{largeur}"
      end
    end
  end
end

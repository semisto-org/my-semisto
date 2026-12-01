require "application_system_test_case"

# Un PDF glissé dans un message de la Messagerie (salon ET message direct) se
# montre comme sur Slack : une carte avec la PREMIÈRE PAGE en aperçu, qui
# s'ouvre en grand dans la visionneuse au lieu de télécharger le fichier.
class ChatPdfPreviewTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-pdf@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @ami ])
  end

  test "dans un salon, le PDF montre sa première page et s'ouvre dans la visionneuse" do
    @salon.recordable.lines.create!(creator: @ami, body: "Regarde l'offre", attachment: pdf("offre.pdf"))
    @salon.recordable.lines.create!(creator: @ami, body: "Et le budget", attachment: pdf("budget.pdf"))

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=chat-attachment-pdf]", count: 2, wait: ATTENTE_SERVEUR
    assert_apercu_charge

    # Le fil s'ouvre en bas : la carte la plus ancienne est au-dessus du pli.
    page.execute_script(<<~JS)
      [...document.querySelectorAll("[data-testid=chat-attachment-pdf]")].find((b) => b.textContent.includes("offre.pdf")).scrollIntoView({ block: "center" })
    JS
    find("[data-testid=chat-attachment-pdf]", text: "offre.pdf").click
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=lightbox-modal] embed[src*='offre.pdf']:not([hidden])"
    assert_selector "[data-testid=lightbox-modal]", text: "offre.pdf"
    screenshot_responsive("chat-pdf-visionneuse")

    # Dans l'ordre de lecture : → mène au PDF posté APRÈS.
    assert_equal "1 / 2", find("[data-testid=lightbox-counter]").text
    page.send_keys(:arrow_right)
    assert_selector "[data-testid=lightbox-modal] embed[src*='budget.pdf']:not([hidden])"

    page.send_keys(:escape)
    assert_no_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
    screenshot_responsive("chat-pdf-apercu")
  end

  test "un PDF diffusé en direct devient lui aussi un aperçu cliquable" do
    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=chat-room]", wait: ATTENTE_SERVEUR

    @salon.recordable.lines.create!(creator: @ami, body: "Tout frais", attachment: pdf("frais.pdf"))
    find("[data-testid=chat-attachment-pdf]", text: "frais.pdf", wait: ATTENTE_SERVEUR).click
    assert_selector "[data-testid=lightbox-modal] embed[src*='frais.pdf']:not([hidden])", wait: ATTENTE_SERVEUR
    # Un seul PDF : ni flèches ni compteur.
    assert_no_selector "[data-testid=lightbox-next]:not([hidden])"
  end

  test "dans un message direct, même carte, même visionneuse" do
    message = @conversation.ping_messages.create!(creator: @ami, body: "Voici le plan")
    message.files.attach(pdf("plan.pdf"))

    sign_in_as @user
    visit messagerie_ping_path(@conversation)
    assert_selector "[data-testid=chat-attachment-pdf]", text: "plan.pdf", wait: ATTENTE_SERVEUR
    assert_apercu_charge

    find("[data-testid=chat-attachment-pdf]").click
    assert_selector "[data-testid=lightbox-modal] embed[src*='plan.pdf']:not([hidden])", wait: ATTENTE_SERVEUR
  end

  private
    def pdf(nom)
      { io: File.open(Rails.root.join("test/fixtures/files/document.pdf")), filename: nom, content_type: "application/pdf" }
    end

    # L'aperçu est une VRAIE image de la première page, pas une icône : le
    # navigateur l'a chargée et elle a une largeur.
    def assert_apercu_charge
      assert_selector "[data-testid=chat-attachment-pdf-preview]", wait: ATTENTE_SERVEUR
      assert_eventually(true) do
        page.evaluate_script(<<~JS)
          [...document.querySelectorAll("[data-testid=chat-attachment-pdf-preview]")].every((img) => img.complete && img.naturalWidth > 0)
        JS
      end
    end
end

require "application_system_test_case"

# Une image envoyée dans un chat de la Messagerie s'ouvre dans la visionneuse,
# avec en dessous la galerie des autres images partagées dans ce chat
# (Michael, 2026-10-13). ← / → et les vignettes passent d'une image à l'autre.
class ChatImageGalerieTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-galerie@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")

    @projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    @projet.project_memberships.find_or_create_by!(user: @user)
    outil = @projet.tools.find_by(kind: "campfire") || @projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @ami ])
  end

  test "dans un salon, une image s'ouvre avec la galerie des autres images du chat" do
    lignes = @salon.recordable.lines
    lignes.create!(creator: @ami, body: "La haie en avril", attachment: image("haie.png", [ 120, 160, 90 ]))
    lignes.create!(creator: @user, body: "Le verger", attachment: image("verger.png", [ 220, 170, 60 ]))
    lignes.create!(creator: @ami, body: "Un PDF n'est pas une image", attachment: pdf("offre.pdf"))
    lignes.create!(creator: @ami, body: "La mare", attachment: image("mare.png", [ 70, 130, 200 ]))

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=chat-attachment-image]", count: 3, visible: :all, wait: ATTENTE_SERVEUR

    ouvrir_image("verger.png")
    assert_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=lightbox-modal] img[src*='verger.png']:not([hidden])"
    # Trois vignettes, dans l'ordre de lecture, la courante marquée ; le PDF n'y est pas.
    assert_selector "[data-testid=lightbox-galerie]:not([hidden]) [data-testid=lightbox-vignette]", count: 3
    assert_equal %w[haie.png verger.png mare.png], all("[data-testid=lightbox-vignette]").map { |v| v["title"] }
    assert_selector "[data-testid=lightbox-vignette][aria-current=true][title='verger.png']"
    assert_equal "2 / 3", find("[data-testid=lightbox-counter]").text
    assert_vignettes_chargees
    screenshot_responsive("chat-galerie-images")

    page.send_keys(:arrow_right)
    assert_selector "[data-testid=lightbox-modal] img[src*='mare.png']:not([hidden])"
    page.send_keys(:arrow_right) # cyclique : retour à la première
    assert_selector "[data-testid=lightbox-modal] img[src*='haie.png']:not([hidden])"

    find("[data-testid=lightbox-vignette][title='mare.png']").click
    assert_selector "[data-testid=lightbox-modal] img[src*='mare.png']:not([hidden])"
    assert_equal "3 / 3", find("[data-testid=lightbox-counter]").text

    page.send_keys(:escape)
    assert_no_selector "[data-testid=lightbox-modal]:not([hidden])", wait: ATTENTE_SERVEUR

    # Le PDF garde sa visionneuse, sans galerie ni images dans sa navigation.
    find("[data-testid=chat-attachment-pdf]").click
    assert_selector "[data-testid=lightbox-modal] embed[src*='offre.pdf']:not([hidden])", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=lightbox-galerie]:not([hidden])"
    assert_no_selector "[data-testid=lightbox-next]:not([hidden])"
  end

  test "une image diffusée en direct rejoint la galerie" do
    @salon.recordable.lines.create!(creator: @ami, body: "Avant", attachment: image("avant.png", [ 120, 160, 90 ]))

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "[data-testid=chat-attachment-image]", count: 1, visible: :all, wait: ATTENTE_SERVEUR

    @salon.recordable.lines.create!(creator: @ami, body: "Tout frais", attachment: image("frais.png", [ 200, 90, 80 ]))
    assert_selector "[data-testid=chat-attachment-image]", count: 2, visible: :all, wait: ATTENTE_SERVEUR

    ouvrir_image("frais.png")
    assert_selector "[data-testid=lightbox-modal] img[src*='frais.png']:not([hidden])", wait: ATTENTE_SERVEUR
    assert_equal %w[avant.png frais.png], all("[data-testid=lightbox-vignette]").map { |v| v["title"] }
    assert_equal "2 / 2", find("[data-testid=lightbox-counter]").text
  end

  test "une image seule s'ouvre sans galerie ni flèches" do
    @salon.recordable.lines.create!(creator: @ami, body: "Unique", attachment: image("seule.png", [ 120, 160, 90 ]))

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    ouvrir_image("seule.png")
    assert_selector "[data-testid=lightbox-modal] img[src*='seule.png']:not([hidden])", wait: ATTENTE_SERVEUR
    assert_no_selector "[data-testid=lightbox-galerie]:not([hidden])"
    assert_no_selector "[data-testid=lightbox-next]:not([hidden])"
  end

  test "dans un message direct, même visionneuse, même galerie" do
    message = @conversation.ping_messages.create!(creator: @ami, body: "Les photos du chantier")
    message.files.attach(image("chantier-1.png", [ 140, 110, 80 ]))
    message.files.attach(image("chantier-2.png", [ 90, 150, 110 ]))

    sign_in_as @user
    visit messagerie_ping_path(@conversation)
    assert_selector "[data-testid=chat-attachment-image]", count: 2, visible: :all, wait: ATTENTE_SERVEUR

    ouvrir_image("chantier-1.png")
    assert_selector "[data-testid=lightbox-modal] img[src*='chantier-1.png']:not([hidden])", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=lightbox-galerie]:not([hidden]) [data-testid=lightbox-vignette]", count: 2
    page.send_keys(:arrow_right)
    assert_selector "[data-testid=lightbox-modal] img[src*='chantier-2.png']:not([hidden])"
  end

  private
    def ouvrir_image(nom)
      page.execute_script(<<~JS)
        [...document.querySelectorAll("[data-testid=chat-attachment-image]")].find((a) => a.dataset.lightboxTitle === #{nom.to_json}).scrollIntoView({ block: "center" })
      JS
      find("[data-testid=chat-attachment-image][data-lightbox-title='#{nom}']").click
    end

    # Une vraie image, d'une couleur unie : la galerie se lit à l'œil.
    def image(nom, rgb)
      png = (Vips::Image.black(480, 320) + rgb).cast(:uchar).write_to_buffer(".png")
      { io: StringIO.new(png), filename: nom, content_type: "image/png" }
    end

    def pdf(nom)
      { io: File.open(Rails.root.join("test/fixtures/files/document.pdf")), filename: nom, content_type: "application/pdf" }
    end

    def assert_vignettes_chargees
      assert_eventually(true) do
        page.evaluate_script(<<~JS)
          [...document.querySelectorAll("[data-testid=lightbox-vignette] img")].every((img) => img.complete && img.naturalWidth > 0)
        JS
      end
    end
end

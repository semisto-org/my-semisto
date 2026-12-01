require "application_system_test_case"

# L'aperçu riche d'un lien (#1445) vu au navigateur : la carte sous le message,
# son ✕ réservé à l'auteur, et le retrait.
class LinkPreviewSystemTest < ApplicationSystemTestCase
  PAGE = <<~HTML.freeze
    <meta property="og:title" content="Le jardin-forêt d'Yvoir">
    <meta property="og:description" content="Sept strates, zéro bêchage : la visite guidée du jardin-forêt des 4 Sources.">
    <meta property="og:site_name" content="Semisto">
    <meta property="og:image" content="https://cdn.exemple.org/foret.png">
  HTML

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all
    @ami = User.create!(email_address: "ami-apercu@terranova.test", password: "password-ami-1234", full_name: "Ami Dupont")
    Membership.create!(user: @ami, hub: @hub, role: "member")
    projet = Project.create!(hub: @hub, name: "Verger Dupont", kind: "circle", creator: @user)
    projet.project_memberships.find_or_create_by!(user: @user)
    projet.project_memberships.find_or_create_by!(user: @ami)
    outil = projet.tools.find_by(kind: "campfire") || projet.install_tool!(kind: "campfire", name: "Chat", creator: @user)
    @salon = outil.root_recording

    @fetcher_avant = LinkPreview.fetcher
    png = File.binread(Rails.root.join("test/fixtures/files/avatar.png"))
    LinkPreview.fetcher = LinkPreview::Fetcher.new(
      resolveur: ->(_) { [ "93.184.216.34" ] },
      transport: ->(uri, *) { uri.host == "cdn.exemple.org" ? [ 200, { "content-type" => "image/png" }, png ] : [ 200, { "content-type" => "text/html" }, PAGE ] }
    )
  end

  teardown { LinkPreview.fetcher = @fetcher_avant }

  test "la carte sous le message ; seul l'auteur peut la retirer" do
    a_moi = @salon.recordable.lines.create!(creator: @user, body: "La visite : https://exemple.org/jardin")
    a_lui = @salon.recordable.lines.create!(creator: @ami, body: "Et https://exemple.org/verger")
    [ a_moi, a_lui ].each { |ligne| LinkPreviewJob.perform_now(ligne, ligne.premier_lien_externe) }

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    assert_selector "#campfire_line_#{a_moi.id} [data-testid=link-preview]", wait: ATTENTE_SERVEUR
    assert_selector "#campfire_line_#{a_moi.id} [data-testid=link-preview-title]", text: "Le jardin-forêt d'Yvoir"
    assert_selector "#campfire_line_#{a_moi.id} [data-testid=link-preview-image]"
    assert_selector "#campfire_line_#{a_lui.id} [data-testid=link-preview]"
    assert_no_selector "#campfire_line_#{a_lui.id} [data-testid=link-preview-remove]"
    screenshot_responsive("messagerie-apercu-lien")

    accept_confirm { find("#campfire_line_#{a_moi.id} [data-testid=link-preview-remove]").click }
    assert_no_selector "#campfire_line_#{a_moi.id} [data-testid=link-preview]", wait: ATTENTE_SERVEUR
    assert_selector "#campfire_line_#{a_lui.id} [data-testid=link-preview]"
  end

  test "liens Google : une carte par lien, et « Aperçu » ouvre la visionneuse" do
    doc = "https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcdEf/edit?usp=drive_link"
    tableur = "https://docs.google.com/spreadsheets/d/1ZyXwVuTsRqPoNmLkJiHgFeDcBa9876543210zyxWv/edit"
    ligne = @salon.recordable.lines.create!(creator: @ami, body: "La synthèse des ateliers : #{doc} et le parallèle : #{tableur}")
    LinkPreviewJob.perform_now(ligne, doc)
    ligne.link_preview.update!(title: "Synthèse des ateliers de design", description: "Modifié le 18 septembre 2026 par Eric")
    autre = @salon.recordable.lines.create!(creator: @user, body: "Et le parallèle : #{tableur}")
    LinkPreviewJob.perform_now(autre, tableur)

    sign_in_as @user
    visit messagerie_salon_path(@salon)
    carte = "#campfire_line_#{ligne.id} [data-testid=link-preview][data-google=document]"
    assert_selector carte, wait: ATTENTE_SERVEUR
    assert_selector "#campfire_line_#{ligne.id} [data-testid=link-preview]", count: 2
    assert_selector "#{carte} [data-testid=link-preview-title]", text: "Synthèse des ateliers de design"
    assert_no_selector "#{carte} [data-testid=link-preview-site]"
    assert_selector "#{carte} [data-testid=link-preview-description]", text: "Modifié le 18 septembre 2026 par Eric"
    assert_selector "#campfire_line_#{autre.id} [data-testid=link-preview-title]", text: "Feuille de calcul"
    screenshot_responsive("messagerie-apercu-google")

    # « Aperçu » ouvre le document dans la visionneuse des PDF.
    find("#{carte} [data-testid=link-preview-google-toggle]").click
    assert_selector "[data-testid=lightbox-modal]"
    assert_selector "[data-testid=lightbox-google][src='https://docs.google.com/document/d/1AbCdEfGhIjKlMnOpQrStUvWxYz0123456789abcdEf/preview']"
    assert_selector "[data-testid=lightbox-fullsize][href='#{doc}']", text: "Ouvrir dans Google"
    find("[data-testid=lightbox-close]").click
    assert_no_selector "[data-testid=lightbox-modal]"
  end
end

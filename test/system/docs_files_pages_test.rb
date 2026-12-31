require "application_system_test_case"

# Vérif UI (Capybara/Selenium) des DEUX pages « dead-link » comblées à l'issue #9 :
#   • uploads#show      — page fichier : aperçu + métadonnées + « Remplacer par une
#                         nouvelle version » + « Toutes les versions » (ISC-151/152).
#   • cloud_links#show  — page propre d'un lien cloud : métadonnées + bouton vers le
#                         service d'origine (ISC-152).
# Produit aussi les screenshots (desktop + mobile) joints à la PR.
class DocsFilesPagesTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub  = @user.memberships.order(:created_at, :id).first.hub

    @project = Project.create!(hub: @hub, name: "Jardin Dupont", kind: "design", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  # ── Page fichier : aperçu image + Remplacer + une version archivée ─────────
  test "la page fichier montre l'aperçu, le form Remplacer et l'historique des versions (ISC-151/152)" do
    up = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: Upload.new(caption: "Plan de masse — parcelle nord"), title: "avatar.png")
    up.recordable.file.attach(
      io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
      filename: "avatar.png", content_type: "image/png")

    # Une version antérieure, pour que « Toutes les versions » ait du contenu.
    new_blob = ActiveStorage::Blob.create_and_upload!(
      io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
      filename: "avatar-v2.png", content_type: "image/png")
    up.recordable.replace_with!(new_blob, author: @user)

    sign_in_as @user
    visit upload_path(up, ancienne: 1)

    assert_selector "h1", text: "avatar", wait: SERVER_WAIT
    assert_selector "[data-testid='upload-preview'] img"                 # aperçu image inline
    assert_text "Plan de masse — parcelle nord"                          # légende
    assert_text "Type"                                                   # métadonnées
    assert_selector "[data-testid='upload-download']"
    assert_selector "[data-testid='upload-replace-form'] input[type='file']"
    assert_selector "[data-testid='upload-versions'] [data-testid='version-download']", minimum: 1
    screenshot_responsive "docsfiles-file-page"
  end

  # ── Page lien cloud : celle de l'app React (la v1 y redirige) ─────────────
  # Le rendu à 390 px de l'ancienne page v1 (ISC-152) : la page React tient aussi sans déborder.
  test "la page d'un lien cloud, dans l'app React, tient à 390 px sans déborder (ISC-152)" do
    cl = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: CloudLink.new(url: "https://drive.google.com/file/d/abc123/une-adresse-assez-longue-pour-tester-la-coupure",
        service: "google_drive", notes: "Devis fournisseur, version 2"),
      title: "Doc partagé")

    sign_in_as @user
    visit hubs_path(ancienne: 1)
    within("[data-testid=hub-list] li", text: @hub.name) { js_click("button", text: I18n.t("hubs.switch")) }
    assert_no_current_path hubs_path, ignore_query: true, wait: SERVER_WAIT

    on_mobile do
      visit "/app/projects/#{@project.id}/documents/link/#{cl.id}"
      assert_selector "h1", text: "Doc partagé", wait: SERVER_WAIT
      assert_text "Google Drive"
      assert_equal 0, page.evaluate_script(
        "document.documentElement.scrollWidth - document.documentElement.clientWidth"),
        "la page du lien cloud ne déborde pas horizontalement à 390 px"
    end
  end
end

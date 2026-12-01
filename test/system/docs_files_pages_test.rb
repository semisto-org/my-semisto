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
    visit upload_path(up)

    assert_selector "h1", text: "avatar", wait: ATTENTE_SERVEUR
    assert_selector "[data-testid='upload-preview'] img"                 # aperçu image inline
    assert_text "Plan de masse — parcelle nord"                          # légende
    assert_text "Type"                                                   # métadonnées
    assert_selector "[data-testid='upload-download']"
    assert_selector "[data-testid='upload-replace-form'] input[type='file']"
    assert_selector "[data-testid='upload-versions'] [data-testid='version-download']", minimum: 1
    screenshot_responsive "docsfiles-file-page"
  end

  # ── Page lien cloud : métadonnées + bouton vers le service ─────────────────
  test "la page d'un lien cloud expose l'URL et un bouton vers le service d'origine (ISC-152)" do
    cl = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: CloudLink.new(url: "https://drive.google.com/file/d/abc123",
        service: "google_drive", notes: "Devis fournisseur — v2"),
      title: "Doc partagé")

    sign_in_as @user
    visit cloud_link_path(cl)

    assert_selector "h1", text: "Doc partagé", wait: ATTENTE_SERVEUR
    assert_text "Google Drive"                                           # service humanisé
    assert_text "Devis fournisseur — v2"                                 # notes
    open = find("[data-testid='cloud-link-open']")
    assert_equal "https://drive.google.com/file/d/abc123", open[:href]
    assert_equal "_blank", open[:target]
    assert_selector "[data-testid='cloud-link-url']"
    screenshot_responsive "docsfiles-cloudlink-page"
  end
end

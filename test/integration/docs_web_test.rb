require "test_helper"

class DocsWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @vault = @project.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
  end

  test "create a document via the web" do
    assert_difference -> { Document.count }, 1 do
      post vault_documents_path(@vault), params: { document: { title: "Charte", body: "<div>Les règles</div>" } }
    end
    # La page du document (titre en h1) est celle de l'app React (#294) : `Document.test.tsx`.
    document = Recording.where(recordable_type: "Document").order(:created_at).last
    assert_equal "Charte", document.title
    assert_redirected_to document_path(document)
  end

  test "upload a file via the web" do
    file = fixture_file_upload("sample.txt", "text/plain")
    assert_difference -> { Upload.count }, 1 do
      post vault_uploads_path(@vault), params: { upload: { file: file, caption: "Échantillon" } }
    end
    assert Recording.where(recordable_type: "Upload").last.recordable.file.attached?
  end

  # ISC-151/152 — page fichier : aperçu + métadonnées + « Remplacer » + « Toutes les versions ».
  test "la page fichier montre les métadonnées, le téléchargement et le form Remplacer" do
    up = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: Upload.new(caption: "Plan de masse"), title: "avatar.png")
    up.recordable.file.attach(
      io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
      filename: "avatar.png", content_type: "image/png")

    get upload_path(up, ancienne: 1)
    assert_response :success
    assert_select "h1", text: /avatar\.png/
    assert_select "[data-testid=upload-preview]"
    assert_select "[data-testid=upload-download]"
    assert_select "[data-testid=upload-replace-form][enctype=?]", "multipart/form-data"
    assert_select "[data-testid=upload-versions]"
    assert_select "body", text: /Plan de masse/   # légende affichée
  end

  # ISC-151 — « Remplacer par une nouvelle version » archive l'ancien blob puis échange.
  test "remplacer un fichier archive l'ancienne version et échange le blob" do
    up = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
      recordable: Upload.new, title: "libre.txt")
    up.recordable.file.attach(fixture_file_upload("sample.txt", "text/plain"))

    replacement = fixture_file_upload("avatar.png", "image/png")
    assert_difference -> { up.recordable.upload_versions.count }, 1 do
      post replace_upload_path(up), params: { upload: { file: replacement } }
    end
    assert_redirected_to upload_path(up)
    assert_equal "avatar.png", up.recordable.reload.file.filename.to_s

    # La page de l'écran React (`/app/.../fichier/:id`) lit l'historique : sa règle est prouvée dans
    # `api_my_project_uploads_test` (« remplacer : la version d'avant est gardée, téléchargeable ») ; la
    # page v1, gardée par `?ancienne=1`, liste la version archivée, téléchargeable.
    follow_redirect!
    assert_response :redirect
    get upload_path(up, ancienne: 1)
    assert_select "[data-testid=upload-versions] [data-testid=version-download]"
  end

  # ISC-152 : un lien cloud ouvre SA PROPRE page (métadonnées + bouton vers le service). Dans l'app
  # React pour un projet ordinaire (`LienCloud.test.tsx`) ; la v1 redirige, sauf pour une session
  # Academy, dont la page v1 reste servie : c'est elle que ce test mesure.
  test "la page d'un lien cloud expose l'URL et un bouton vers le service" do
    session = Project.create!(hub: @hub, name: "Session de taille", kind: "academy", creator: @user)
    session.project_memberships.create!(user: @user)
    vault = session.install_tool!(kind: "vault", name: "Docs & Files", creator: @user).root_recording
    cl = Recording.compose!(bucket: session, creator: @user, parent: vault,
      recordable: CloudLink.new(url: "https://drive.google.com/file/d/abc", service: "google_drive", notes: "Devis"),
      title: "Doc partagé")

    get cloud_link_path(cl)
    assert_response :success
    assert_select "h1", text: /Doc partagé/
    assert_select "[data-testid=cloud-link-open][href=?]", "https://drive.google.com/file/d/abc"
    assert_select "[data-testid=cloud-link-url]"
    assert_select "body", text: /Devis/
  end

  # 1079 — menu « + Nouveau » qui regroupe les créations (parité Basecamp).
  test "le vault expose un menu + Nouveau regroupant document/import/dossier/lien cloud" do
    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=vault-new-menu]", 1
    assert_select "[data-testid=vault-new-menu] [data-testid=vault-new-document][href=?]", new_vault_document_path(@vault)
    assert_select "[data-testid=vault-new-menu] [data-testid=vault-new-cloud-link][href=?]", new_vault_cloud_link_path(@vault, ancienne: 1)
    assert_select "[data-testid=vault-new-menu] [data-testid=vault-upload-form]", 1
    assert_select "[data-testid=vault-new-menu] [data-testid=vault-folder-form]", 1
  end

  # 1069 — barre tri / filtre par type + menu ••• par élément (parité Basecamp).
  test "le vault expose la barre tri/filtre et un ••• par élément" do
    doc = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Archives")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=vault-toolbar]", 1
    assert_select "[data-testid=vault-type-filter] [data-testid=vault-filter]", 5  # Tout/Dossiers/Documents/Fichiers/Liens
    assert_select "[data-testid=vault-sort]", 1
    assert_select "[data-testid=vault-item]", 2
    # Chaque item porte un ••• dont le panneau propose Ouvrir + Corbeille.
    assert_select "[data-testid=vault-item] [data-testid=overflow-trigger]", 2
    assert_select "[data-testid=item-open]", minimum: 2
    assert_select "form[action=?]", trash_recording_path(doc)
  end

  test "le filtre par type ne montre que les documents" do
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Vault.new, title: "Archives")

    get vault_path(@vault, type: "documents", ancienne: 1)
    assert_response :success
    assert_match "Charte", response.body
    # ISC-154 — l'assertion portait sur le corps BRUT ; depuis que la barre
    # d'actions groupées propose un dossier de destination, le nom d'un dossier
    # apparaît légitimement dans la page sans être listé. Ce que le filtre promet,
    # c'est qu'aucun dossier n'est RENDU COMME ÉLÉMENT — c'est donc ce qu'on teste.
    assert_select "[data-testid=vault-item]", 1
    assert_select "[data-testid=vault-item]" do |items|
      assert_no_match(/Archives/, items.first.to_s)
    end
  end

  # Passe 2026-07-19 — les liens cloud sont listés dans le coffre (ils étaient
  # invisibles : créés mais jamais rendus) + filtre « Liens » dédié.
  test "un lien cloud apparaît dans le coffre et via le filtre Liens" do
    cl = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                            recordable: CloudLink.new(url: "https://docs.google.com/x", service: "google_docs"),
                            title: "Tableur de suivi")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Charte")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=vault-item]", 2
    assert_select "a[href=?]", cloud_link_path(cl)

    get vault_path(@vault, type: "cloud_links", ancienne: 1)
    assert_response :success
    assert_match "Tableur de suivi", response.body
    assert_no_match(/Charte/, response.body)
  end

  # 1069 — une image du coffre s'ouvre en lightbox (aperçu sans navigation).
  test "une image expose un déclencheur d'aperçu lightbox et la modale est présente" do
    up = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                            recordable: Upload.new(caption: "Plan"), title: "avatar.png")
    up.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                              filename: "avatar.png", content_type: "image/png")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-controller~=lightbox]", 1
    assert_select "[data-testid=lightbox-modal]", 1
    assert_select "button[data-testid=vault-preview][data-lightbox-type-param=image]", 1
    # Un fichier non prévisualisable reste un lien vers sa page.
    txt = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Upload.new, title: "notes.txt")
    txt.recordable.file.attach(io: StringIO.new("hello"), filename: "notes.txt", content_type: "text/plain")
    get vault_path(@vault, ancienne: 1)
    assert_select "a[href=?]", upload_path(txt)
  end

  # ISC-148 — bloc « En publiant, prévenir… » dans le composer document.
  test "le composer document expose le bloc notify et prévient les personnes choisies" do
    other = users(:two)
    @project.project_memberships.create!(user: other)

    # Le bloc « En publiant, prévenir… » du composeur est celui de l'app React (#294) : `Document.test.tsx`
    # (« prévient des personnes précises ») et `api_my_project_documents_test` (le composeur dit les abonnés
    # et les personnes à choisir). Le composeur v1 reste servi en session Academy (`notify_chooser_web_test`).
    get new_vault_document_path(@vault)
    assert_redirected_to "/app/projects/#{@project.id}/documents/new?folder=#{@vault.id}"

    # Publier en ciblant `other` → seul `other` reçoit la notification.
    assert_difference -> { Notification.where(recipient: other).count }, 1 do
      post vault_documents_path(@vault), params: {
        document: { title: "Charte", body: "<div>x</div>" },
        notify: "selected", notify_user_ids: [ other.id ]
      }
    end
  end

  # ISC-148/157 — le composer lien cloud expose aussi le bloc « prévenir… ».
  test "le composer lien cloud expose le bloc notify et prévient les personnes choisies" do
    other = users(:two)
    @project.project_memberships.create!(user: other)

    get new_vault_cloud_link_path(@vault, retour: "academio") # le composeur v1 ; sans `return_to`, React le sert (#290/#292)
    assert_response :success
    assert_select "[data-testid=notify-chooser]", 1
    assert_select "[data-testid=notify-picker] [data-testid=notify-user-field]", minimum: 1

    assert_difference -> { Notification.where(recipient: other).count }, 1 do
      post vault_cloud_links_path(@vault), params: {
        cloud_link: { url: "https://drive.example.com/x", title: "Doc externe" },
        notify: "selected", notify_user_ids: [ other.id ]
      }
    end
  end

  # ISC-154 — multi-sélection : cases par élément + barre bulk + corbeille groupée.
  test "le coffre expose la multi-sélection et met les éléments cochés à la corbeille" do
    d1 = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "A")
    d2 = Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "B")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    assert_select "[data-controller~=bulk-select]", 1
    assert_select "[data-testid=vault-bulk-bar]", 1
    assert_select "[data-testid=vault-select-box]", 2
    assert_select "[data-testid=vault-bulk-trash]", 1

    # Action groupée : les deux documents cochés partent à la corbeille.
    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "trash", ids: [ d1.id, d2.id ] }
    assert_response :redirect
    assert_equal "trashed", d1.reload.status
    assert_equal "trashed", d2.reload.status
  end

  test "le bulk ne touche pas un recording hors du coffre visé (scope)" do
    other_vault = @project.install_tool!(kind: "vault", name: "Autre", creator: @user).root_recording
    intruder = Recording.compose!(bucket: @project, creator: @user, parent: other_vault, recordable: Document.new, title: "Intrus")

    post bulk_vault_items_path, params: { vault_id: @vault.id, bulk_action: "trash", ids: [ intruder.id ] }
    assert_response :redirect
    assert_equal "active", intruder.reload.status # hors du coffre visé → épargné
  end

  test "le tri par nom ordonne les documents alphabétiquement" do
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Zèbre")
    Recording.compose!(bucket: @project, creator: @user, parent: @vault, recordable: Document.new, title: "Abeille")

    get vault_path(@vault, sort: "name", type: "documents", ancienne: 1)
    assert_response :success
    assert_operator response.body.index("Abeille"), :<, response.body.index("Zèbre")
  end

  # « File type » de Basecamp, relevé le 2026-08-01 : `?file_type=avif` — la
  # liste n'est pas en dur, c'est celle des extensions RÉELLEMENT présentes.
  test "le coffre filtre par type de fichier, et n'offre que ce qu'il contient" do
    png = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Upload.new, title: "Plan du verger")
    png.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")),
                               filename: "plan.png", content_type: "image/png")
    pdf = Recording.compose!(bucket: @project, creator: @user, parent: @vault,
                             recordable: Upload.new, title: "Devis clôture")
    pdf.recordable.file.attach(io: File.open(Rails.root.join("test/fixtures/files/document.pdf")),
                               filename: "devis.pdf", content_type: "application/pdf")

    get vault_path(@vault, ancienne: 1)
    assert_response :success
    types = css_select("[data-testid=vault-file-type]").map(&:text).map(&:strip)
    assert types.any? { |t| t.include?("PNG") }, "le coffre contient un PNG : il doit l'offrir"
    assert types.any? { |t| t.include?("PDF") }
    assert types.none? { |t| t.include?("DOCX") },
      "une entrée pour un type absent mentirait sur ce que le coffre contient"

    get vault_path(@vault, file_type: "pdf", ancienne: 1)
    assert_response :success
    assert_match "Devis clôture", response.body
    assert_no_match(/Plan du verger/, response.body)
  end

  test "un coffre sans fichier n'affiche pas de menu de type" do
    get vault_path(@vault, ancienne: 1)
    assert_select "[data-testid=vault-file-type]", 0
  end
end

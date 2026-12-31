require "test_helper"

# 2026-10-23 — les carnets : l'admin les dépose et les met en ligne dans
# Réglages, tout membre de l'association les télécharge dans My Semisto, et
# l'API en est le miroir (admins du hub).
class NotebooksTest < ActionDispatch::IntegrationTest
  include PortalOnDedicatedHost

  setup do
    MySemisto::AuthThrottle.reset!
    @hub = hubs(:wallonie)
    @admin = users(:one)
    @one = members(:one_member)
    @two = members(:two_member)
  end

  teardown { MySemisto::AuthThrottle.reset! }

  def pdf = fixture_file_upload("document.pdf", "application/pdf")

  def sign_in_portal(member)
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(member) }
  end

  def bearer(user)
    { "Authorization" => "Bearer #{ApiToken.create!(user: user, hub: @hub, name: "notebooks-#{SecureRandom.hex(3)}").raw_token}" }
  end

  def json = JSON.parse(response.body)

  def sign_in_admin
    sign_in_as @admin
    post switch_hub_path(@hub)
  end

  def notebook!(title: "La greffe pas à pas", published: true, authors: [ @two ])
    notebook = @hub.notebooks.new(created_by: @admin)
    notebook.apply({ title: title, description: "Tout sur la greffe en fente." }, pdf: pdf,
                 author_ids: authors.map(&:id), publish: published)
    notebook
  end

  # ── Réglages du hub ────────────────────────────────────────────────────────

  test "l'admin dépose un carnet et le met en ligne d'emblée" do
    sign_in_admin
    get new_hub_settings_notebook_path
    assert_redirected_to "/app/hub/settings/notebooks" # le formulaire de dépôt est en React

    assert_difference -> { @hub.notebooks.count } do
      post hub_settings_notebooks_path, params: { publish: "1", notebook: {
        title: "La greffe pas à pas", description: "<div>Tout sur la <strong>greffe</strong>.</div>",
        author_ids: [ "", @two.id, @one.id ], pdf: pdf } }
    end
    notebook = @hub.notebooks.last
    assert_redirected_to hub_settings_notebooks_path
    assert notebook.published?
    assert_equal [ @two, @one ], notebook.authors.to_a
    assert_equal @admin, notebook.created_by
  end

  test "sans le bouton « Mettre en ligne », le carnet reste en brouillon ; puis on le publie et on le retire" do
    sign_in_admin
    post hub_settings_notebooks_path, params: { notebook: { title: "Brouillon", pdf: pdf, author_ids: [ "" ] } }
    notebook = @hub.notebooks.last
    refute notebook.published?

    patch publish_hub_settings_notebook_path(notebook)
    assert notebook.reload.published?
    patch unpublish_hub_settings_notebook_path(notebook)
    refute notebook.reload.published?
  end

  test "un carnet sans PDF est refusé, le formulaire revient avec l'erreur" do
    sign_in_admin
    assert_no_difference -> { Notebook.count } do
      post hub_settings_notebooks_path, params: { notebook: { title: "Sans fichier", author_ids: [ "" ] } }
    end
    assert_response :unprocessable_entity
    assert_select "[data-testid=notebook-errors]"
  end

  test "modifier garde le PDF quand on n'en envoie pas, supprimer l'efface" do
    notebook = notebook!
    sign_in_admin
    get edit_hub_settings_notebook_path(notebook)
    assert_redirected_to "/app/hub/settings/notebooks" # description relisible : l'éditeur React la garde
    patch hub_settings_notebook_path(notebook), params: { notebook: { title: "Nouveau titre", author_ids: [ "", @one.id ] } }
    assert_redirected_to hub_settings_notebooks_path
    notebook.reload
    assert_equal "Nouveau titre", notebook.title
    assert notebook.pdf.attached?
    assert_equal [ @one ], notebook.authors.to_a

    assert_difference -> { Notebook.count }, -1 do
      delete hub_settings_notebook_path(notebook)
    end
  end

  test "un membre non admin n'entre pas dans les carnets des Réglages" do
    sign_in_as users(:two)
    get hub_settings_notebooks_path
    assert_redirected_to root_path
  end

  # ── My Semisto ─────────────────────────────────────────────────────────────

  test "un membre voit les carnets en ligne, jamais les brouillons, sans lien de téléchargement" do
    online = notebook!
    notebook!(title: "Brouillon secret", published: false)
    sign_in_portal(@two)
    get "/my/notebooks"
    assert_response :success
    assert_select "[data-testid=notebook-card]", 1
    assert_select "[data-testid=notebook-title]", text: online.title
    assert_select "[data-testid=notebook-authors]", text: "Par Two"
    assert_select "[data-testid=notebook-description]", text: /greffe en fente/
    assert_no_match "Brouillon secret", response.body
    assert_no_match "rails/active_storage", response.body
    assert_no_match online.pdf.filename.to_s, response.body
    assert_select "a[data-testid=notebook-read][href=?]", "/notebooks/#{online.id}"
    assert_select "[data-testid=notebooks-manage]", 0 # Two n'est pas admin
  end

  test "chaque carte montre la première page du carnet en couverture, en image" do
    online = notebook!
    sign_in_portal(@two)
    get "/my/notebooks"
    cover = css_select("img[data-testid=notebook-cover-image]").first
    assert cover, "la carte devrait porter la couverture"
    assert_equal "/notebooks/#{online.id}/cover", cover["src"]

    get "/my#{cover["src"]}" # l'adresse de l'image, lue sur l'adresse dédiée comme la page
    assert_response :success
    assert_match %r{\Aimage/}, response.media_type
    assert_no_match "%PDF", response.body.first(8)
  end

  test "sans aperçu possible, la carte garde l'icône" do
    online = notebook!
    online.pdf.blob.service.delete(online.pdf.key) # fichier absent du disque
    sign_in_portal(@two)
    get "/my/notebooks"
    assert_select "[data-testid=notebook-cover]", 1
    assert_select "img[data-testid=notebook-cover-image]", 0
    get "/my/notebooks/#{online.id}/cover"
    assert_response :not_found
  end

  test "la couverture d'un brouillon n'est pas servie" do
    draft = notebook!(published: false)
    sign_in_portal(@two)
    get "/my/notebooks/#{draft.id}/cover"
    assert_response :not_found
  end

  test "la liseuse compte une lecture et sert le PDF à elle seule" do
    online = notebook!
    sign_in_portal(@two)
    assert_difference -> { online.reads.count } do
      get "/my/notebooks/#{online.id}"
    end
    assert_response :success
    assert_select "[data-controller~=notebook-reader][data-notebook-reader-url-value=?]", "/notebooks/#{online.id}/read"
    assert_no_match "rails/active_storage", response.body

    get "/my/notebooks/#{online.id}/read", headers: { "Sec-Fetch-Dest" => "empty" }
    assert_response :success
    assert_equal "application/pdf", response.media_type
    assert_equal "no-store", response.headers["Cache-Control"]
    assert response.body.start_with?("%PDF")

    # Ouvrir l'adresse dans un onglet ramène à la liseuse.
    get "/my/notebooks/#{online.id}/read", headers: { "Sec-Fetch-Dest" => "document" }
    assert_redirected_to "/my/notebooks/#{online.id}"
  end

  test "un brouillon ne s'ouvre pas dans la liseuse" do
    draft = notebook!(published: false)
    sign_in_portal(@two)
    get "/my/notebooks/#{draft.id}"
    assert_response :not_found
    get "/my/notebooks/#{draft.id}/read"
    assert_response :not_found
  end

  test "l'admin voit qui a lu le carnet" do
    online = notebook!
    online.record_read!(@two)
    online.record_read!(@two)
    online.record_read!(@one)
    sign_in_admin
    get "/api/v1/my/hub/settings/notebooks"
    row = response.parsed_body["hub_settings_notebooks"]["notebooks"].find { |c| c["id"] == online.id }
    assert_match(/\A2 lecteurs · 3 ouvertures · dernière le /, row["stats_label"])
    get hub_settings_notebook_path(online)
    assert_redirected_to "/app/hub/settings/notebooks" # la liste des lecteurs est en React (API ci-dessous)
    get "/api/v1/hub_settings/notebooks/#{online.id}", headers: bearer(@admin)
    assert_equal %w[One Two], json.dig("notebook", "readers").map { _1["name"] }.sort, "deux lecteurs distincts"
  end

  # Le lien vers Réglages mène à l'app : l'adresse dédiée du portail ne le montre pas. La
  # règle se mesure sur l'adresse de l'app, où la page v1 n'est servie qu'en `?ancienne=1`
  # (sinon elle renvoie vers l'écran React).
  test "un admin voit le lien vers la gestion des carnets, un simple membre non" do
    Notebook.propose(member: @one, hub: @hub, attributes: { title: "Les haies fruitières", description: "<div>Planter une haie.</div>" })
    Notebook.propose(member: @two, hub: @hub, attributes: { title: "Le verger de poche", description: "<div>Un verger.</div>" })
    on_app_address do
      sign_in_portal(@one)
      get "/my/notebooks", params: { ancienne: 1 }
      assert_response :success
      assert_select "[data-testid=notebooks-manage]"

      sign_in_portal(@two)
      get "/my/notebooks", params: { ancienne: 1 }
      assert_response :success
      assert_select "[data-testid=notebooks-manage]", 0
    end
  end

  test "la barre de My Semisto mène aux carnets" do
    sign_in_portal(@two)
    get "/my/notebooks"
    assert_select "a[href='/notebooks']"
  end

  # ── API ────────────────────────────────────────────────────────────────────

  test "l'API dépose un carnet par envoi direct, le publie, le liste et le supprime" do
    headers = bearer(@admin)
    # A signed_id seen elsewhere (any file URL carries one) attaches nothing:
    # only a direct upload reserved by ME for THIS hub does.
    stray = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open, filename: "ailleurs.pdf", content_type: "application/pdf")
    post "/api/v1/hub_settings/notebooks", headers: headers, as: :json,
         params: { title: "La greffe", pdf: stray.signed_id }
    assert_response :unprocessable_content
    assert_equal({ "code" => "invalid_signed_id", "field" => "pdf" }, json["error"])
    other_hub = Hub.where.not(id: @hub.id).first
    elsewhere = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open, filename: "ailleurs.pdf", content_type: "application/pdf",
                                                       metadata: { "api_upload" => { "user_id" => @admin.id, "hub_id" => other_hub.id } })
    post "/api/v1/hub_settings/notebooks", headers: headers, as: :json,
         params: { title: "La greffe", pdf: elsewhere.signed_id }
    assert_response :unprocessable_content
    assert_equal 0, @hub.notebooks.where(title: "La greffe").count

    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("document.pdf").open, filename: "greffe.pdf",
                                                  content_type: "application/pdf",
                                                  metadata: { "api_upload" => { "user_id" => @admin.id, "hub_id" => @hub.id } })
    post "/api/v1/hub_settings/notebooks", headers: headers, as: :json,
         params: { title: "La greffe", description: "Pas à pas", pdf: blob.signed_id, author_ids: [ @two.id ] }
    assert_response :created
    id = json.dig("notebook", "id")
    assert_equal false, json.dig("notebook", "published")
    assert_equal [ "Two" ], json.dig("notebook", "authors").map { _1["name"] }
    assert_equal "greffe.pdf", json.dig("notebook", "pdf", "filename")
    assert_includes json.dig("notebook", "description"), "Pas à pas"
    assert_equal 0, json.dig("notebook", "reads")

    patch "/api/v1/hub_settings/notebooks/#{id}/publish", headers: headers, as: :json
    assert_response :success
    assert json.dig("notebook", "published")

    patch "/api/v1/hub_settings/notebooks/#{id}", headers: headers, as: :json, params: { published: false, title: "Greffe" }
    assert_response :success
    assert_equal "Greffe", json.dig("notebook", "title")
    assert_equal false, json.dig("notebook", "published")

    Notebook.find(id).record_read!(@two)
    get "/api/v1/hub_settings/notebooks", headers: headers
    assert_response :success
    assert_equal [ id ], json["notebooks"].map { _1["id"] }
    assert_equal 1, json["notebooks"].first["readers_count"]
    get "/api/v1/hub_settings/notebooks/#{id}", headers: headers
    assert_equal [ "Two" ], json.dig("notebook", "readers").map { _1["name"] }

    delete "/api/v1/hub_settings/notebooks/#{id}", headers: headers
    assert_response :no_content
    refute Notebook.exists?(id)
  end

  test "l'API refuse un carnet sans PDF, et un non-admin" do
    post "/api/v1/hub_settings/notebooks", headers: bearer(@admin), as: :json, params: { title: "Sans PDF" }
    assert_response :unprocessable_content
    assert_equal "invalid", json["code"] || json.dig("error", "code")

    get "/api/v1/hub_settings/notebooks", headers: bearer(users(:two))
    assert_response :forbidden
  end
end

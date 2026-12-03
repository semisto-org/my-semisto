require "test_helper"

# v2, les liens cloud d'un coffre « Docs & fichiers » :
#   GET   /api/v1/my/projects/:project_id/cloud_links/new   (le formulaire)
#   POST  /api/v1/my/projects/:project_id/cloud_links       (ajouter)
#   GET   /api/v1/my/projects/:project_id/cloud_links/:id   (la page)
#   PATCH /api/v1/my/projects/:project_id/cloud_links/:id   (modifier)
# Ce que ce banc gèle :
# - ajouter passe par `CloudLink.post!` (qui est prévenu compris) ; une adresse
#   manquante ou qui n'est pas web est refusée sous un code nommé ;
# - modifier passe par `CloudLink#revise!` ; les clés absentes gardent leur
#   valeur ; un titre vidé retombe sur l'adresse ;
# - un lien doit vivre sous un coffre visible du projet, hors corbeille ;
# - un lecteur est refusé en 403 read_only_project ; un hub étranger, 404.
class ApiMyProjectCloudLinksTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ], hub: @hub)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: "invite_only")
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @coffre = p.install_tool!(kind: "vault", creator: @autre).root_recording
      p
    end
  end

  def dossier(projet, titre, parent: @coffre)
    Current.set(user: @autre, hub: projet.hub) do
      Recording.compose!(bucket: projet, creator: @autre, parent: parent, recordable: Vault.new, title: titre)
    end
  end

  def lien(projet, url, parent: @coffre, titre: nil, notes: nil)
    Current.set(user: @autre, hub: projet.hub) do
      CloudLink.post!(parent, creator: @autre, url: url, service: nil, notes: notes, title: titre, notify: "none")
    end
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/cloud_links"
  def erreur = JSON.parse(response.body).dig("error", "code")

  def lire(p, l)
    get "#{base(p)}/#{l.id}"
    assert_response :success
    JSON.parse(response.body)["project_cloud_link"]
  end

  test "le formulaire : le dossier, qui prévenir, les services de la v1" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    get "#{base(p)}/new", params: { vault_id: plans.id }
    assert_response :success
    c = JSON.parse(response.body)["cloud_link_composer"]
    assert_equal({ "id" => plans.id, "title" => "Plans" }, c["vault"])
    assert_includes c["services"], { "cle" => "google_drive", "libelle" => "Google Drive" }
    assert_includes c["services"], { "cle" => "other", "libelle" => "Autre service" }
  end

  test "ajouter : dans le dossier, l'adresse normalisée, le titre par défaut, qui est prévenu" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    assert_difference -> { Recording.where(recordable_type: "CloudLink").count }, 1 do
      post base(p), params: { vault_id: plans.id, url: "drive.google.com/file/d/abc", title: " ", notes: "<p>Le relevé</p>",
                              notify: "none" }, headers: ORIGINE, as: :json
    end
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("cloud_link", "id"))
    assert_equal [ plans.id, "https://drive.google.com/file/d/abc", "https://drive.google.com/file/d/abc" ], [ r.parent_id, r.recordable.url, r.title ]
    assert_includes r.recordable.notes.to_s, "Le relevé"
    page = lire(p, r)
    assert_equal [ "google_drive", "Google Drive", "https://drive.google.com/file/d/abc" ],
                 page["lien"].values_at("service_effectif", "service_libelle", "url_sure")
    assert page.dig("edit", "notes_editable")
  end

  test "ajouter : une adresse manquante, qui n'est pas web, ou un service inconnu est refusé" do
    p = projet("Verger")
    assert_no_difference -> { Recording.where(recordable_type: "CloudLink").count } do
      post base(p), params: { url: "" }, headers: ORIGINE, as: :json
      assert_equal "url_required", erreur
      post base(p), params: { url: "ftp://exemple.org/plan" }, headers: ORIGINE, as: :json
      assert_equal "url_invalid", erreur
      post base(p), params: { url: "https://exemple.org", service: "myspace" }, headers: ORIGINE, as: :json
      assert_equal [ "invalid", "service" ], [ erreur, JSON.parse(response.body).dig("error", "field") ]
    end
  end

  test "modifier : les clés absentes gardent leur valeur ; un titre vidé retombe sur l'adresse" do
    p = projet("Verger")
    l = lien(p, "https://exemple.org/plan", titre: "Plan", notes: "<p>Relevé</p>")
    patch "#{base(p)}/#{l.id}", params: { service: "nextcloud" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal [ "Plan", "https://exemple.org/plan", "nextcloud" ], [ l.reload.title, l.recordable.url, l.recordable.service ]
    assert_includes l.recordable.notes.to_s, "Relevé"

    patch "#{base(p)}/#{l.id}", params: { url: "https://exemple.org/v2", title: "", notes: "" }, headers: ORIGINE, as: :json
    assert_response :success
    page = JSON.parse(response.body)["project_cloud_link"]
    assert_equal [ "https://exemple.org/v2", "https://exemple.org/v2" ], page["lien"].values_at("title", "url")
    assert_nil page.dig("lien", "notes_html")

    patch "#{base(p)}/#{l.id}", params: { url: "pas une adresse" }, headers: ORIGINE, as: :json
    assert_equal "url_invalid", erreur
    assert_equal "https://exemple.org/v2", l.recordable.reload.url
  end

  test "hors d'un coffre visible ou à la corbeille : 404" do
    p = projet("Verger")
    jete = lien(p, "https://exemple.org/jete")
    Current.set(user: @autre, hub: @hub) { jete.trash! }
    get "#{base(p)}/#{jete.id}"
    assert_response :not_found

    autre = projet("Ailleurs")
    l = lien(autre, "https://exemple.org/ailleurs")
    get "#{base(p)}/#{l.id}"
    assert_response :not_found
    patch "#{base(p)}/#{l.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :not_found
  end

  test "un lecteur lit, mais n'ajoute ni ne modifie : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    l = lien(p, "https://exemple.org/plan", titre: "Plan")
    page = lire(p, l)
    assert_not page.dig("projet", "writable")
    assert_nil page["edit"]
    get "#{base(p)}/new"
    assert_equal "read_only_project", erreur
    post base(p), params: { url: "https://exemple.org/x" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{l.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    assert_equal "Plan", l.reload.title
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    p = projet("Secret", hub: hubs(:catalunya), membres: [])
    l = lien(p, "https://exemple.org/confidentiel", titre: "confidentiel")
    memberships(:one_catalunya).delete
    get "#{base(p)}/#{l.id}"
    assert_response :not_found
    assert_not_includes response.body, "confidentiel"

    reset!
    get "#{base(p)}/#{l.id}"
    assert_response :unauthorized
  end
end

require "test_helper"

# v2, les fichiers d'un coffre « Docs & fichiers » :
#   POST  /api/v1/my/projects/:project_id/uploads              (déposer)
#   GET   /api/v1/my/projects/:project_id/uploads/:id          (la page)
#   PATCH /api/v1/my/projects/:project_id/uploads/:id          (renommer, annoter)
#   POST  /api/v1/my/projects/:project_id/uploads/:id/replace  (nouvelle version)
# Ce que ce banc gèle :
# - la page donne des liens signés (téléchargement et aperçu), les versions,
#   les voisins du dossier, le fil, et `edit` pour qui écrit ;
# - un fichier doit vivre sous un coffre visible du projet, hors corbeille ;
# - déposer prend des `signed_id` réservés par MOI pour CE hub ; un échec ne
#   défait pas les autres ;
# - remplacer garde la version d'avant ; des notes à pièce jointe ne se
#   réécrivent pas d'ici ;
# - un lecteur est refusé en 403 read_only_project ; un hub étranger, 404.
class ApiMyProjectUploadsTest < ActionDispatch::IntegrationTest
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @me
  end

  def projet(name, membres: [ @me ], hub: @hub)
    Current.set(user: @other_one, hub: hub) do
      p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one, access: "invite_only")
      ([ @other_one ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @vault = p.install_tool!(kind: "vault", creator: @other_one).root_recording
      p
    end
  end

  def dossier(project, title, parent: @vault)
    Current.set(user: @other_one, hub: project.hub) do
      Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Vault.new, title: title)
    end
  end

  def fichier(project, name, parent: @vault, contenu: "plan")
    Current.set(user: @other_one, hub: project.hub) do
      r = Recording.compose!(bucket: project, creator: @other_one, parent: parent, recordable: Upload.new, title: name)
      r.recordable.file.attach(io: StringIO.new(contenu), filename: name, content_type: "application/pdf")
      r.recordable.save!
      r
    end
  end

  def reserve(name = "photo.png", par: @me, hub: @hub)
    ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: name, content_type: "image/png",
                                           metadata: { "api_upload" => { "user_id" => par.id, "hub_id" => hub.id } }).signed_id
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/uploads"

  def erreur = JSON.parse(response.body).dig("error", "code")

  def read(p, f)
    get "#{base(p)}/#{f.id}"
    assert_response :success
    JSON.parse(response.body)["project_upload"]
  end

  test "la page : liens signés, voisins du dossier, fil et edit pour qui écrit" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    a = fichier(p, "a.pdf", parent: plans)
    b = fichier(p, "b.pdf", parent: plans)
    c = fichier(p, "c.pdf", parent: plans)
    Current.set(user: @other_one, hub: @hub) do
      b.recordable.update!(caption: "Version signée", notes: "<p>Vient du <strong>géomètre</strong>.</p>")
    end

    page = read(p, b)
    assert page.dig("projet", "writable")
    assert_equal({ "id" => plans.id, "title" => "Plans" }, page["dossier"])
    assert_equal "Version signée", page.dig("fichier", "caption")
    assert_includes page.dig("fichier", "notes_html"), "<strong>géomètre</strong>"
    file = page.dig("fichier", "file")
    assert_equal [ "b.pdf", "application/pdf" ], [ file["filename"], file["content_type"] ]
    assert_match %r{/rails/active_storage/blobs/}, file["download_url"]
    assert_match %r{/rails/active_storage/blobs/}, file["preview_url"]
    assert_equal({ "id" => a.id, "title" => "a.pdf" }, page.dig("neighbours", "previous"))
    assert_equal({ "id" => c.id, "title" => "c.pdf" }, page.dig("neighbours", "following"))
    assert_equal [], page["versions"]
    assert page.dig("edit", "notes_editable")
    assert_includes page.dig("edit", "notes_source_html"), "géomètre"
    assert_nil read(p, a).dig("neighbours", "previous")
  end

  # Les règles que portait la page v1 d'un fichier (`uploads#show`, dont le gabarit reste servi par
  # `?ancienne=1`) et que l'écran React lit ici.
  test "les voisins : l'ordre de la liste du coffre, jamais au-delà du dossier, rien pour un fichier seul" do
    p = projet("Verger")
    root = fichier(p, "racine.pdf")
    plans = dossier(p, "Plans")
    single = fichier(p, "seul.pdf", parent: plans)
    page = read(p, single)
    assert_nil page.dig("neighbours", "previous")
    assert_nil page.dig("neighbours", "following")
    # Le fichier de la racine ne devient pas le voisin d'un fichier du sous-dossier, ni l'inverse.
    assert_nil read(p, root).dig("neighbours", "following")

    first = fichier(p, "z-premier.pdf", parent: plans)
    last = fichier(p, "a-dernier.pdf", parent: plans)
    order = VaultOrdering.apply(plans.children.active.where(recordable_type: "Upload")).to_a.map(&:id)
    assert_equal [ single.id, first.id, last.id ], order, "l'ordre de la liste : par création, pas par nom"
    middle = read(p, first)
    assert_equal single.id, middle.dig("neighbours", "previous", "id")
    assert_equal last.id, middle.dig("neighbours", "following", "id")
    assert_nil read(p, last).dig("neighbours", "following")
  end

  test "l'aperçu et la transcription suivent le type : lien d'aperçu pour tout fichier, « transcribable » pour l'audio et la vidéo seulement" do
    p = projet("Verger")
    types = { "note.mp3" => "audio/mpeg", "iphone.m4a" => "audio/mp4", "ancien.caf" => "audio/x-caf",
              "visite.mp4" => "video/mp4", "visite.mov" => "video/quicktime",
              "plan.pdf" => "application/pdf", "photo.png" => "image/png", "archive.zip" => "application/zip" }
    received = types.to_h do |name, type|
      r = Current.set(user: @other_one, hub: @hub) do
        rec = Recording.compose!(bucket: p, creator: @other_one, parent: @vault, recordable: Upload.new, title: name)
        rec.recordable.file.attach(io: StringIO.new("octets"), filename: name, content_type: type, identify: false)
        rec.recordable.save!
        rec
      end
      [ name, read(p, r).fetch("fichier") ]
    end
    received.each do |name, record|
      assert_equal types.fetch(name), record.dig("file", "content_type"), "#{name} : le type reste brut"
      assert_match %r{/rails/active_storage/blobs/}, record.dig("file", "preview_url"), name
      assert_match %r{/rails/active_storage/blobs/}, record.dig("file", "download_url"), name
    end
    assert_equal %w[ancien.caf iphone.m4a note.mp3 visite.mov visite.mp4], received.select { |_, f| f["transcribable"] }.keys.sort
  end

  test "un fichier glissé dans un document n'a pas de page ici (sa page reste v1)" do
    p = projet("Verger")
    document = Current.set(user: @other_one, hub: @hub) { Recording.compose!(bucket: p, creator: @other_one, parent: @vault, recordable: Document.new, title: "Charte") }
    record = fichier(p, "annexe.pdf", parent: document)
    get "#{base(p)}/#{record.id}"
    assert_response :not_found
  end

  test "hors d'un coffre visible ou à la corbeille : 404" do
    p = projet("Verger")
    discarded = fichier(p, "jete.pdf")
    Current.set(user: @other_one, hub: @hub) { discarded.trash! }
    get "#{base(p)}/#{discarded.id}"
    assert_response :not_found

    other = projet("Ailleurs")
    f = fichier(other, "ailleurs.pdf")
    get "#{base(p)}/#{f.id}"
    assert_response :not_found
  end

  test "déposer : chaque fichier dans le dossier ; un signed_id étranger échoue seul" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    at_me = reserve("plan-1.png")
    not_mine = reserve("intrus.png", par: @other_one)
    assert_difference -> { Recording.where(bucket: p, recordable_type: "Upload").count }, 1 do
      post base(p), params: { vault_id: plans.id, signed_ids: [ at_me, not_mine ], caption: "Chantier" }, headers: ORIGIN, as: :json
    end
    assert_response :created
    body = JSON.parse(response.body)
    r = Recording.find(body["uploads"].first["id"])
    assert_equal [ "plan-1.png", plans.id, "Chantier" ], [ r.title, r.parent_id, r.recordable.caption ]
    assert r.recordable.file.attached?
    assert_equal [ { "signed_id" => not_mine, "code" => "invalid_signed_id" } ], body["failures"]

    post base(p), params: { signed_ids: [ reserve("autre-hub.png", hub: hubs(:catalunya)) ] }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
    assert_equal "no_file_added", erreur
    assert_equal "invalid_signed_id", JSON.parse(response.body)["failures"].first["code"]

    post base(p), params: { signed_ids: [] }, headers: ORIGIN, as: :json
    assert_equal "files_required", erreur

    elsewhere = projet("Ailleurs")
    post base(p), params: { vault_id: elsewhere.tools.find_by(kind: "vault").root_recording.id, signed_ids: [ reserve ] }, headers: ORIGIN, as: :json
    assert_response :not_found
  end

  test "renommer, légender, annoter ; des notes à pièce jointe ne se réécrivent pas d'ici" do
    p = projet("Verger")
    f = fichier(p, "scan0007.pdf")
    patch "#{base(p)}/#{f.id}", params: { title: "Plan cadastral", caption: "2026", notes: "<p>Du notaire.</p>" }, headers: ORIGIN, as: :json
    assert_response :success
    page = JSON.parse(response.body)["project_upload"]
    assert_equal [ "Plan cadastral", "2026" ], [ page.dig("fichier", "title"), page.dig("fichier", "caption") ]
    assert_includes page.dig("fichier", "notes_html"), "Du notaire."
    assert_equal "updated", Event.where(target: f).last.action

    patch "#{base(p)}/#{f.id}", params: { title: " " }, headers: ORIGIN, as: :json
    assert_equal "title_required", erreur

    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "croquis.png", content_type: "image/png")
    Current.set(user: @other_one, hub: @hub) do
      f.recordable.update!(notes: %(<p>Voir :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    end
    edit = read(p, f)["edit"]
    assert edit["notes_editable"]
    assert_includes edit["notes_source_html"], blob.attachable_sgid
    # Le texte corrigé, la pièce gardée par son sgid.
    patch "#{base(p)}/#{f.id}", params: { notes: edit["notes_source_html"].sub("Voir", "Revoir") }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [ "croquis.png" ], f.recordable.reload.notes.body.attachments.map { _1.attachable.filename.to_s }
    # Un sgid d'un fichier qui n'est pas dans ces notes ne s'attache pas.
    foreign = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    patch "#{base(p)}/#{f.id}", params: { notes: %(<p>Autre</p><action-text-attachment sgid="#{foreign.attachable_sgid}"></action-text-attachment>) }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal [], f.recordable.reload.notes.body.attachments.map { _1.attachable.filename.to_s }
    patch "#{base(p)}/#{f.id}", params: { title: "Plan du notaire" }, headers: ORIGIN, as: :json
    assert_response :success
  end

  test "remplacer : la version d'avant est gardée, téléchargeable" do
    p = projet("Verger")
    f = fichier(p, "plan.pdf")
    post "#{base(p)}/#{f.id}/replace", params: { signed_id: reserve("plan-v2.png") }, headers: ORIGIN, as: :json
    assert_response :success
    page = JSON.parse(response.body)["project_upload"]
    assert_equal "plan-v2.png", page.dig("fichier", "file", "filename")
    assert_equal 1, page["versions"].size
    assert_equal "plan.pdf", page["versions"].first["filename"]
    assert_match %r{/rails/active_storage/blobs/}, page["versions"].first.dig("file", "download_url")

    post "#{base(p)}/#{f.id}/replace", params: { signed_id: reserve("x.png", par: @other_one) }, headers: ORIGIN, as: :json
    assert_equal "invalid_signed_id", erreur
  end

  test "un lecteur lit, mais ne dépose, ne renomme ni ne remplace : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    f = fichier(p, "plan.pdf")
    page = read(p, f)
    assert_not page.dig("projet", "writable")
    assert_nil page["edit"]
    post base(p), params: { signed_ids: [ reserve ] }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{f.id}", params: { title: "Piraté" }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    post "#{base(p)}/#{f.id}/replace", params: { signed_id: reserve }, headers: ORIGIN, as: :json
    assert_equal "read_only_project", erreur
    assert_equal "plan.pdf", f.reload.title
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    p = projet("Secret", hub: hubs(:catalunya), membres: [])
    f = fichier(p, "confidentiel.pdf")
    memberships(:one_catalunya).delete
    get "#{base(p)}/#{f.id}"
    assert_response :not_found
    assert_not_includes response.body, "confidentiel"

    reset!
    get "#{base(p)}/#{f.id}"
    assert_response :unauthorized
  end
end

require "test_helper"

# v2, les documents d'un coffre « Docs & fichiers » :
#   GET   /api/v1/my/projects/:project_id/documents/new   (le composeur)
#   POST  /api/v1/my/projects/:project_id/documents       (publier, brouillon, programmer)
#   GET   /api/v1/my/projects/:project_id/documents/:id   (la page)
#   PATCH /api/v1/my/projects/:project_id/documents/:id   (modifier)
# Ce que ce banc gèle :
# - la page lit le corps rendu et assaini, l'historique, le fil, et `edit`
#   pour qui écrit dans le projet (un document se corrige à plusieurs) ;
# - un document doit vivre sous un coffre visible du projet, hors corbeille,
#   dans un dossier du projet : sinon 404 ;
# - publier passe par `Document.post!` (« qui est prévenu ») ; le brouillon et
#   la programmation retiennent le dossier ; une date passée est refusée ;
# - modifier garde la version d'avant ; un corps avec pièce jointe ne se
#   réécrit pas d'ici (422 body_not_editable) ;
# - un lecteur est refusé en 403 read_only_project ; un hub étranger, 404.
class ApiMyProjectDocumentsTest < ActionDispatch::IntegrationTest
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

  def document(projet, titre, corps: "<p>Le plan de plantation.</p>", parent: @coffre)
    Current.set(user: @autre, hub: projet.hub) do
      Document.post!(parent, creator: @autre, title: titre, body: corps, notify: "none")
    end
  end

  def base(p) = "/api/v1/my/projects/#{p.id}/documents"

  def erreur = JSON.parse(response.body).dig("error", "code")

  def lire(p, d)
    get "#{base(p)}/#{d.id}"
    assert_response :success
    JSON.parse(response.body)["project_document"]
  end

  test "la page : corps assaini, dossier, historique, fil et edit pour qui écrit" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    d = document(p, "Plan du verger", parent: plans,
                                      corps: %(<p>Voir <a href="https://exemple.org/plan">le plan</a></p><script>alert(1)</script>))
    Current.set(user: @autre, hub: @hub) do
      d.recordable.revise!(author: @autre, title: nil, body: "<p>Version deux.</p>")
      Recording.compose!(bucket: p, creator: @autre, parent: d, recordable: Comment.new(body: "<p>Merci</p>"))
    end

    page = lire(p, d)
    assert page.dig("projet", "writable")
    assert_equal({ "id" => plans.id, "title" => "Plans" }, page["dossier"])
    assert_equal "Plan du verger", page.dig("document", "title")
    assert_includes page.dig("document", "body_html"), "Version deux."
    assert_equal 1, page["versions"].size
    assert_includes page["versions"].first["body_html"], %(<a href="https://exemple.org/plan">le plan</a>)
    assert_not_includes page["versions"].first["body_html"], "<script"
    assert_equal 1, page["commentaires"].size
    assert page["abonnes"].any? { _1["id"] == @autre.id }
    assert page.dig("edit", "body_editable")
    assert_includes page.dig("edit", "body_source_html"), "Version deux."
  end

  test "hors d'un coffre visible, à la corbeille ou dans un dossier à la corbeille : 404" do
    p = projet("Verger")
    jete = document(p, "Jeté")
    Current.set(user: @autre, hub: @hub) { jete.trash! }
    get "#{base(p)}/#{jete.id}"
    assert_response :not_found

    sous = dossier(p, "Archives")
    cache = document(p, "Caché", parent: sous)
    Current.set(user: @autre, hub: @hub) { sous.trash! }
    get "#{base(p)}/#{cache.id}"
    assert_response :not_found

    autre = projet("Ailleurs", membres: [ @moi ])
    d = document(autre, "Pas d'ici")
    get "#{base(p)}/#{d.id}"
    assert_response :not_found

  end

  test "le composeur : dossier choisi, abonnés sans moi, personnes à choisir" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    get "#{base(p)}/new"
    assert_response :success
    c = JSON.parse(response.body)["document_composer"]
    assert_equal @coffre.id, c.dig("vault", "id")
    assert_equal [ @autre.id ], c["subscribers"].map { _1["id"] }
    assert_not_includes c["people"].map { _1["id"] }, @moi.id

    get "#{base(p)}/new", params: { vault_id: plans.id }
    assert_equal plans.id, JSON.parse(response.body).dig("document_composer", "vault", "id")

    ailleurs = projet("Ailleurs")
    get "#{base(p)}/new", params: { vault_id: ailleurs.tools.find_by(kind: "vault").root_recording.id }
    assert_response :not_found
  end

  test "publier : dans le dossier, seules les personnes choisies sont prévenues" do
    p = projet("Verger")
    plans = dossier(p, "Plans")
    assert_difference -> { Notification.where(kind: "document").count }, 1 do
      post base(p), params: { vault_id: plans.id, title: "Compte rendu", body: "<p>Samedi, <strong>9 h</strong>.</p>",
                              notify: "selected", notify_user_ids: [ @autre.id ] }, headers: ORIGINE, as: :json
    end
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("document", "id"))
    assert_equal [ "Compte rendu", plans.id ], [ r.title, r.parent_id ]
    assert_includes r.recordable.body.to_s, "<strong>9 h</strong>"
    assert_equal @autre, Notification.where(kind: "document").last.recipient

    post base(p), params: { title: " ", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "title_required", erreur
  end

  test "brouillon et programmation : le dossier est retenu, une date passée est refusée" do
    p = projet("Verger")
    post base(p), params: { commit_action: "draft", title: "À relire", body: "<p>Premier jet</p>" }, headers: ORIGINE, as: :json
    assert_response :created
    d = @moi.drafts.order(:id).last
    assert_equal [ "document", @coffre.id, nil ], [ d.kind, d.vault_recording_id, d.publish_at ]

    post base(p), params: { commit_action: "draft", title: "Vide", body: "<p> </p>" }, headers: ORIGINE, as: :json
    assert_equal "body_required", erreur

    assert_no_difference -> { @moi.drafts.count } do
      post base(p), params: { commit_action: "schedule", title: "Trop tard", body: "<p>x</p>",
                              publish_at: 1.hour.ago.in_time_zone(@hub.timezone).strftime("%Y-%m-%dT%H:%M") }, headers: ORIGINE, as: :json
    end
    assert_equal "publish_at_past", erreur
    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "publish_at_required", erreur

    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>Demain</p>", publish_at: "2030-01-15T09:30" },
                  headers: ORIGINE, as: :json
    assert_response :created
    assert_equal Time.find_zone(@hub.timezone).parse("2030-01-15 09:30"), @moi.drafts.order(:id).last.publish_at
    assert_equal 0, Recording.where(bucket: p, recordable_type: "Document").count
  end

  test "modifier : un autre membre corrige, la version d'avant est gardée" do
    p = projet("Verger")
    d = document(p, "Plan")
    patch "#{base(p)}/#{d.id}", params: { title: "Plan corrigé", body: "<p>Nouvelle version.</p>" }, headers: ORIGINE, as: :json
    assert_response :success
    page = JSON.parse(response.body)["project_document"]
    assert_equal "Plan corrigé", page.dig("document", "title")
    assert_includes page.dig("document", "body_html"), "Nouvelle version."
    assert_equal 1, page["versions"].size
    assert_includes page["versions"].first["body_html"], "Le plan de plantation."

    patch "#{base(p)}/#{d.id}", params: { title: "" }, headers: ORIGINE, as: :json
    assert_equal "title_required", erreur
  end

  test "une pièce jointe : le corps ne se réécrit pas d'ici, le titre si" do
    p = projet("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    d = document(p, "Le plan", corps: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    edit = lire(p, d)["edit"]
    assert_equal false, edit["body_editable"]
    assert_nil edit["body_source_html"]

    patch "#{base(p)}/#{d.id}", params: { title: "Écrasé", body: "<p>Sans le plan</p>" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "body_not_editable", erreur

    patch "#{base(p)}/#{d.id}", params: { title: "Le plan du verger" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal "Le plan du verger", d.reload.title
    assert_equal 1, d.recordable.reload.body.body.attachments.size
  end

  test "un lecteur lit, mais ne compose, ne publie ni ne modifie : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    d = document(p, "Compte rendu")
    page = lire(p, d)
    assert_not page.dig("projet", "writable")
    assert_nil page["edit"]
    get "#{base(p)}/new"
    assert_equal "read_only_project", erreur
    post base(p), params: { title: "Intrus", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    patch "#{base(p)}/#{d.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert_equal "Compte rendu", d.reload.title
  end

  test "un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    ailleurs = hubs(:catalunya)
    p = projet("Secret", hub: ailleurs, membres: [])
    d = document(p, "Confidentiel")
    memberships(:one_catalunya).delete
    get "#{base(p)}/#{d.id}"
    assert_response :not_found
    assert_not_includes response.body, "Confidentiel"

    reset!
    get "#{base(p)}/#{d.id}"
    assert_response :unauthorized
  end
end

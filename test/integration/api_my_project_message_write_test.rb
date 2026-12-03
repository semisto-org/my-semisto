require "test_helper"

# v2, écrire sur le tableau de messages d'un projet :
#   GET    /api/v1/my/projects/:project_id/messages/new     (le composeur)
#   POST   /api/v1/my/projects/:project_id/messages         (publier, brouillon, programmer)
#   PATCH  /api/v1/my/projects/:project_id/messages/:id     (modifier)
#   POST   /api/v1/my/projects/:project_id/messages/:id/pin (épingler ; DELETE désépingle)
# Ce que ce banc gèle :
# - le composeur dit le tableau, les catégories proposées, les abonnés que
#   « prévenir » touchera (sans moi) et les personnes à choisir ;
# - publier passe par `Message.post!` : catégorie, « qui est prévenu » ;
# - le brouillon et la publication programmée retiennent tableau et catégorie ;
# - modifier suit `Message#editable_by?` (auteur ou admin du hub), et la page
#   n'offre le corps à l'éditeur que s'il n'a pas de pièce jointe ;
# - épingler plafonne à dix par tableau (422 pin_cap) ;
# - un lecteur (projet sur invitation dont je ne suis pas) est refusé en 403
#   read_only_project partout ; un tableau inconnu ou un hub étranger, 404.
class ApiMyProjectMessageWriteTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member") # un admin du hub écrit partout
    sign_in_as @moi
  end

  def projet(nom, membres: [ @moi ], createur: @autre)
    Current.set(user: createur, hub: @hub) do
      p = Project.create!(hub: @hub, name: nom, kind: "circle", creator: createur, access: "invite_only")
      ([ createur ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @tableau = p.install_tool!(kind: "message_board", creator: createur).root_recording
      p
    end
  end

  def poster(projet, titre, corps: "<p>Rendez-vous samedi au verger.</p>", auteur: @autre)
    Current.set(user: auteur, hub: projet.hub) do
      Message.post!(@tableau, creator: auteur, title: titre, body: corps, notify: "none")
    end
  end

  def erreur = JSON.parse(response.body).dig("error", "code")

  def base(p) = "/api/v1/my/projects/#{p.id}/messages"

  test "le composeur : tableau, catégories, abonnés sans moi, personnes à choisir" do
    p = projet("Verger", membres: [ @moi ])
    get "#{base(p)}/new"
    assert_response :success
    c = JSON.parse(response.body)["message_composer"]
    assert_equal({ "id" => @tableau.id, "title" => @tableau.title }, c["board"])
    assert_equal MessageCategory.where(bucket: p).ordered.map(&:id), c["categories"].map { _1["id"] }
    assert(c["categories"].none? { _1["news"] })
    assert_equal [ @autre.id ], c["subscribers"].map { _1["id"] }
    assert_not_includes c["people"].map { _1["id"] }, @moi.id
    assert_includes c["people"].map { _1["id"] }, @autre.id

    get "#{base(p)}/new", params: { board_id: 0 }
    assert_response :not_found
  end

  test "publier : catégorie posée, seules les personnes choisies sont prévenues" do
    p = projet("Verger")
    MessageCategory.seed_defaults!(p)
    categorie = MessageCategory.where(bucket: p).ordered.second
    assert_difference -> { Notification.where(kind: "message").count }, 1 do
      post base(p), params: { title: "Taille d'hiver", body: "<p>Samedi, <strong>9 h</strong>.</p>", category_id: categorie.id,
                              notify: "selected", notify_user_ids: [ @autre.id ] }, headers: ORIGINE, as: :json
    end
    assert_response :created
    r = Recording.find(JSON.parse(response.body).dig("message", "id"))
    assert_equal "Taille d'hiver", r.title
    assert_equal @tableau.id, r.parent_id
    assert_equal categorie, r.recordable.message_category
    assert_includes r.recordable.body.to_s, "<strong>9 h</strong>"
    assert_equal @autre, Notification.where(kind: "message").last.recipient
    assert r.subscribed?(@moi)

    post base(p), params: { title: " ", body: "<p>Sans titre</p>" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "title_required", erreur
  end

  test "enregistrer le brouillon et programmer : le tableau et la catégorie sont retenus" do
    p = projet("Verger")
    MessageCategory.seed_defaults!(p)
    categorie = MessageCategory.where(bucket: p).ordered.first
    assert_difference -> { @moi.drafts.count }, 1 do
      post base(p), params: { commit_action: "draft", title: "À relire", body: "<p>Premier jet</p>", category_id: categorie.id, notify: "none" },
                    headers: ORIGINE, as: :json
    end
    assert_response :created
    d = @moi.drafts.order(:id).last
    assert_equal [ "message", @tableau.id, categorie.id, "none", nil ], [ d.kind, d.message_board_recording_id, d.message_category_id, d.notify_mode, d.publish_at ]

    post base(p), params: { commit_action: "draft", title: "Vide", body: "<p> </p>" }, headers: ORIGINE, as: :json
    assert_equal "body_required", erreur

    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>Demain</p>" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "publish_at_required", erreur

    assert_no_difference -> { @moi.drafts.count } do
      post base(p), params: { commit_action: "schedule", title: "Trop tard", body: "<p>Hier</p>", publish_at: 1.hour.ago.in_time_zone(@hub.timezone).strftime("%Y-%m-%dT%H:%M") },
                    headers: ORIGINE, as: :json
    end
    assert_response :unprocessable_content
    assert_equal "publish_at_past", erreur

    post base(p), params: { commit_action: "schedule", title: "Plus tard", body: "<p>Demain</p>", publish_at: "2030-01-15T09:30" },
                  headers: ORIGINE, as: :json
    assert_response :created
    d = @moi.drafts.order(:id).last
    assert_equal Time.find_zone(@hub.timezone).parse("2030-01-15 09:30"), d.publish_at
    assert_equal @tableau.id, d.message_board_recording_id
    assert_equal 0, Recording.where(bucket: p, recordable_type: "Message").count
  end

  test "modifier : l'auteur corrige titre, corps et catégorie ; un autre membre est refusé" do
    p = projet("Verger")
    m = poster(p, "Coquille", auteur: @moi)
    page = JSON.parse((get("#{base(p)}/#{m.id}") && response.body))["project_message"]
    assert page.dig("edit", "body_editable")
    assert_includes page.dig("edit", "body_source_html"), "Rendez-vous samedi"
    categorie = MessageCategory.where(bucket: p).ordered.first
    assert_includes page.dig("edit", "categories").map { _1["id"] }, categorie.id

    patch "#{base(p)}/#{m.id}", params: { title: "Corrigé", body: "<p>Dimanche plutôt.</p>", category_id: categorie.id },
                                headers: ORIGINE, as: :json
    assert_response :success
    corps = JSON.parse(response.body)["project_message"]
    assert_equal "Corrigé", corps.dig("message", "title")
    assert_equal categorie.id, corps.dig("message", "category", "id")
    assert_includes corps.dig("message", "body_html"), "Dimanche plutôt."

    patch "#{base(p)}/#{m.id}", params: { category_id: "" }, headers: ORIGINE, as: :json
    assert_nil m.recordable.reload.message_category

    patch "#{base(p)}/#{m.id}", params: { title: "" }, headers: ORIGINE, as: :json
    assert_equal "title_required", erreur

    autre = poster(p, "Pas à moi")
    assert_nil JSON.parse((get("#{base(p)}/#{autre.id}") && response.body)).dig("project_message", "edit")
    patch "#{base(p)}/#{autre.id}", params: { title: "Piraté" }, headers: ORIGINE, as: :json
    assert_response :forbidden
    assert_equal "not_editable", erreur
    assert_equal "Pas à moi", autre.reload.title
  end

  test "un admin du hub modifie le message d'un autre ; une pièce jointe garde le corps hors de l'éditeur" do
    memberships(:one_wallonie).update_column(:role, "admin")
    p = projet("Verger")
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    m = poster(p, "Le plan", corps: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    get "#{base(p)}/#{m.id}"
    edit = JSON.parse(response.body).dig("project_message", "edit")
    assert_equal false, edit["body_editable"]
    assert_nil edit["body_source_html"]

    patch "#{base(p)}/#{m.id}", params: { title: "Le plan du verger" }, headers: ORIGINE, as: :json
    assert_response :success
    assert_equal "Le plan du verger", m.reload.title
    assert_equal 1, m.recordable.reload.body.body.attachments.size

    # Un PATCH direct du corps perdrait la pièce jointe : refusé, rien ne bouge.
    patch "#{base(p)}/#{m.id}", params: { title: "Écrasé", body: "<p>Sans le plan</p>" }, headers: ORIGINE, as: :json
    assert_response :unprocessable_content
    assert_equal "body_not_editable", erreur
    assert_equal "Le plan du verger", m.reload.title
    assert_equal 1, m.recordable.reload.body.body.attachments.size
  end

  test "épingler et désépingler, dix au plus par tableau" do
    p = projet("Verger")
    messages = 11.times.map { poster(p, "Message #{_1}") }
    messages.first(10).each do |m|
      post "#{base(p)}/#{m.id}/pin", headers: ORIGINE
      assert_response :no_content
    end
    assert messages.first.recordable.reload.pinned?
    post "#{base(p)}/#{messages.last.id}/pin", headers: ORIGINE
    assert_response :unprocessable_content
    assert_equal "pin_cap", erreur
    assert_not messages.last.recordable.reload.pinned?

    delete "#{base(p)}/#{messages.first.id}/pin", headers: ORIGINE
    assert_response :no_content
    assert_not messages.first.recordable.reload.pinned?
  end

  test "archiver et mettre à la corbeille passent par la spine, avec le hub du projet" do
    p = projet("Verger")
    a = poster(p, "À ranger")
    t = poster(p, "À jeter")
    entetes = ORIGINE.merge("X-Hub-Id" => p.hub_id.to_s)
    post "/api/v1/recordings/#{a.id}/archive", headers: entetes
    assert_response :success
    assert_equal "archived", a.reload.status
    delete "/api/v1/recordings/#{t.id}", headers: entetes
    assert_response :success
    assert_equal "trashed", t.reload.status
    get "#{base(p)}/#{t.id}"
    assert_response :not_found
  end

  test "un lecteur ne compose, ne publie, n'épingle ni ne modifie : 403 read_only_project" do
    p = projet("Standard fermé", membres: [])
    m = poster(p, "Compte rendu")
    get "#{base(p)}/new"
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    post base(p), params: { title: "Intrus", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    post base(p), params: { commit_action: "draft", title: "Intrus", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_equal "read_only_project", erreur
    post "#{base(p)}/#{m.id}/pin", headers: ORIGINE
    assert_response :forbidden
    assert_equal "read_only_project", erreur
    assert_not m.recordable.reload.pinned?
    assert_equal 0, @moi.drafts.count
  end

  test "un projet d'un hub dont je ne suis pas membre : 404 ; sans session : 401" do
    ailleurs = hubs(:catalunya)
    p = Current.set(user: @autre, hub: ailleurs) do
      Project.create!(hub: ailleurs, name: "Ailleurs", kind: "circle", creator: @autre, access: "all_access")
    end
    memberships(:one_catalunya).delete
    get "#{base(p)}/new"
    assert_response :not_found
    post base(p), params: { title: "x", body: "<p>x</p>" }, headers: ORIGINE, as: :json
    assert_response :not_found

    reset!
    get "#{base(p)}/new"
    assert_response :unauthorized
  end
end

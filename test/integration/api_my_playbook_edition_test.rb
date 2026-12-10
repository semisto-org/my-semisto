require "test_helper"

# v2, écrire le Playbook (/api/v1/my/playbook : chapitres, co-auteurs, pages,
# ordre, corbeille). Ce que ce banc gèle, d'après la v1 (`PlaybookTest`) :
# - l'admin crée, renomme, ordonne et supprime un chapitre ; il accorde et
#   retire un co-auteur ; un membre ne gère aucun chapitre (403) ;
# - un co-auteur écrit, modifie, ordonne et supprime les pages de SON chapitre ;
#   ailleurs, une nouvelle page est un 404 et une modification un 403 ;
# - modifier garde la version d'avant, et qui modifie devient auteur ;
# - un texte qui porte des pièces jointes se modifie en v1 ;
# - la corbeille : seul l'admin la lit et restaure ;
# - même origine ; tout geste refusé en prise d'identité ; isolation des hubs.
# Personnes fictives.
class ApiMyPlaybookEditionTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @admin = users(:one)  # admin de Wallonie
    @membre = users(:two) # membre de Wallonie
    @hub = hubs(:wallonie)
    @hub.ensure_hq!(@admin)
    @chapitre = PlaybookChapter.compose!(hub: @hub, creator: @admin, title: "Notre gouvernance")
    @publiee = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Prise de décision",
                                                body: "<p>Nous décidons par consentement.</p>", status: "published")
    @seconde = PlaybookPage.compose!(@chapitre, creator: @admin, title: "Nos rôles", body: "<p>Rôles</p>", status: "published")
  end

  def json = JSON.parse(response.body)

  def connecter(user)
    sign_in_as user
    post switch_hub_path(@hub)
  end

  def ecrire(verbe, chemin, params = {})
    send(verbe, "/api/v1/my/playbook#{chemin}", params: params, headers: ORIGINE, as: :json)
  end

  test "l'admin crée, renomme, ordonne et supprime un chapitre" do
    connecter @admin
    ecrire :post, "/chapters", { title: "  ", description: "<p>x</p>" }
    assert_response :unprocessable_content
    assert_equal "title_required", json.dig("error", "code")

    ecrire :post, "/chapters", { title: "L'essence de Semisto", description: "<p>Qui nous sommes</p>" }
    assert_response :created
    assert_equal "Chapitre créé.", json["notice"]
    id = json.dig("playbook_chapter", "id")
    chapitre = Recording.find(id)
    assert_equal 1, chapitre.recordable.position
    assert_match "Qui nous sommes", chapitre.recordable.description.to_s

    get "/api/v1/my/playbook/chapters/#{id}/edit"
    assert_response :success
    edit = json["playbook_chapter_edit"]
    assert_equal({ "position" => 2, "total" => 2 }, edit["rang"])
    assert edit["description"]["editable"]
    assert_match "Qui nous sommes", edit["description"]["source_html"]
    assert_equal "/playbook/chapters/#{id}/edit", edit["v1"], "toujours : c'est là qu'on ajoute une image"

    ecrire :patch, "/chapters/#{id}", { title: "L'essence", description: "<p>Notre raison d'être</p>" }
    assert_response :success
    assert_equal "L'essence", chapitre.reload.title
    assert_match "raison d'être", chapitre.recordable.reload.description.to_s

    ecrire :patch, "/chapters/#{id}/move", { direction: "up" }
    assert_response :success
    assert_equal [ "L'essence", "Notre gouvernance" ], Playbook.chapitres(@hub).map(&:title)
    assert_equal 1, json.dig("playbook_chapter_edit", "rang", "position")
    ecrire :patch, "/chapters/#{id}/move", { direction: "sideways" }
    assert_response :unprocessable_content

    ecrire :delete, "/chapters/#{id}"
    assert_response :success
    assert_equal "/app/playbook", json["lien"]
    assert_equal "trashed", chapitre.reload.status
  end

  test "l'admin accorde et retire un co-auteur, choisi dans l'équipe du hub" do
    connecter @admin
    get "/api/v1/my/playbook/chapters/#{@chapitre.id}/edit"
    assert_includes json.dig("playbook_chapter_edit", "candidats").map { _1["id"] }, @membre.id

    ecrire :post, "/chapters/#{@chapitre.id}/coauthors", { user_id: @membre.id }
    assert_response :success
    assert @chapitre.recordable.coauthor?(@membre)
    assert_equal [ @membre.id ], json.dig("playbook_chapter_edit", "coauteurs").map { _1["id"] }
    assert_match @membre.display_name, json["notice"]

    etranger = User.create!(full_name: "Noa Ailleurs", email_address: "noa.ailleurs@exemple.org", password: "password123noa")
    ecrire :post, "/chapters/#{@chapitre.id}/coauthors", { user_id: etranger.id }
    assert_response :unprocessable_content
    assert_not @chapitre.recordable.coauthor?(etranger)

    ecrire :delete, "/chapters/#{@chapitre.id}/coauthors/#{@membre.id}"
    assert_response :success
    assert_not @chapitre.recordable.reload.coauthor?(@membre)
  end

  test "un membre ne gère aucun chapitre, n'écrit pas de page et ne lit pas la corbeille" do
    connecter @membre
    ecrire :post, "/chapters", { title: "Pirate" }
    assert_response :forbidden
    assert_equal "admins_only", json.dig("error", "code")
    get "/api/v1/my/playbook/chapters/#{@chapitre.id}/edit"
    assert_response :forbidden
    ecrire :post, "/chapters/#{@chapitre.id}/coauthors", { user_id: @membre.id }
    assert_response :forbidden
    ecrire :delete, "/chapters/#{@chapitre.id}"
    assert_response :forbidden

    get "/api/v1/my/playbook/chapters/#{@chapitre.id}/pages/new"
    assert_response :not_found
    ecrire :post, "/chapters/#{@chapitre.id}/pages", { title: "Pirate" }
    assert_response :not_found
    get "/api/v1/my/playbook/pages/#{@publiee.id}/edit"
    assert_response :forbidden
    ecrire :patch, "/pages/#{@publiee.id}", { title: "Pirate" }
    assert_response :forbidden
    ecrire :delete, "/pages/#{@publiee.id}"
    assert_response :forbidden
    ecrire :patch, "/pages/#{@publiee.id}/move", { direction: "down" }
    assert_response :forbidden
    get "/api/v1/my/playbook/trash"
    assert_response :forbidden

    assert_equal 1, Playbook.chapitres(@hub).count
    assert_equal "Prise de décision", @publiee.reload.title
    assert_equal "active", @publiee.status
  end

  test "un co-auteur écrit, modifie, ordonne et supprime les pages de son chapitre" do
    @chapitre.recordable.coauthorships.create!(user: @membre, granted_by: @admin)
    connecter @membre

    get "/api/v1/my/playbook/chapters/#{@chapitre.id}/pages/new"
    assert_response :success
    formulaire = json["playbook_page_new"]
    assert_equal [ @membre.id ], formulaire["auteurs"]
    assert_equal %w[draft review published], formulaire["statuts"].map { _1["cle"] }
    assert_includes formulaire["membres"].map { _1["id"] }, @admin.id

    ecrire :post, "/chapters/#{@chapitre.id}/pages", { title: "Le pôle Academy", body: "<p>Formations</p>", status: "bientôt" }
    assert_response :unprocessable_content
    ecrire :post, "/chapters/#{@chapitre.id}/pages", { title: "Le pôle Academy", body: "<p>Formations</p>", review_on: "demain" }
    assert_response :unprocessable_content
    assert_equal "review_on", json.dig("error", "field")

    ecrire :post, "/chapters/#{@chapitre.id}/pages",
           { title: "Le pôle Academy", body: "<p>Formations</p>", status: "published", key_page: true, review_on: "2027-03-01", author_ids: [ @membre.id, 999_999 ] }
    assert_response :created
    page = Recording.where(recordable_type: "PlaybookPage").order(:id).last
    assert_equal "/app/playbook/pages/#{page.id}", json["lien"]
    assert_equal "Page créée.", json["notice"]
    assert_equal [ @membre ], page.recordable.authors.to_a
    assert page.recordable.key_page
    assert_equal Date.new(2027, 3, 1), page.recordable.review_on
    assert page.subscribed?(@membre)

    get "/api/v1/my/playbook/pages/#{@publiee.id}/edit"
    assert_response :success
    edit = json["playbook_page_edit"]
    assert_equal "published", edit["statut"]
    assert edit["corps"]["editable"]
    assert_match "consentement", edit["corps"]["source_html"]
    assert_equal [ @admin.id ], edit["auteurs"]

    ecrire :patch, "/pages/#{@publiee.id}", { title: "Décider ensemble", body: "<p>Nous décidons ensemble.</p>", status: "review" }
    assert_response :success
    p = @publiee.recordable.reload
    assert_equal "Décider ensemble", @publiee.reload.title
    assert_equal "review", p.status
    assert_equal 1, p.versions.count
    assert_includes p.authors, @membre

    ecrire :patch, "/pages/#{@publiee.id}", { author_ids: [] }
    assert_equal [ @membre ], p.reload.authors.to_a, "sans auteur choisi, c'est la personne qui écrit"

    ecrire :patch, "/pages/#{@seconde.id}/move", { direction: "up" }
    assert_response :success
    assert_equal [ "Nos rôles", "Décider ensemble", "Le pôle Academy" ], json.dig("playbook_chapter", "pages").map { _1["titre"] }

    ecrire :delete, "/pages/#{page.id}"
    assert_response :success
    assert_equal "/app/playbook/chapitres/#{@chapitre.id}", json["lien"]
    assert_equal "trashed", page.reload.status
  end

  test "un texte qui porte une pièce jointe se reprend dans l'éditeur, pièce gardée par son sgid" do
    blob = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("GIF89a"), filename: "semeur.gif", content_type: "image/gif")
    @publiee.recordable.revise!(author: @admin, body: %(<p>Avant</p><action-text-attachment signed-id="#{blob.signed_id}"></action-text-attachment>))
    connecter @admin
    get "/api/v1/my/playbook/pages/#{@publiee.id}/edit"
    edit = json["playbook_page_edit"]
    assert edit["corps"]["editable"]
    assert_includes edit["corps"]["source_html"], "sgid="

    # Sans `body`, le corps et ses pièces jointes restent.
    ecrire :patch, "/pages/#{@publiee.id}", { title: "Prise de décision", status: "published", key_page: false }
    assert_response :success
    assert_equal [ blob ], @publiee.recordable.reload.body.body.attachables

    # Le texte corrigé, la pièce renvoyée : elle reste.
    ecrire :patch, "/pages/#{@publiee.id}", { body: edit["corps"]["source_html"].sub("Avant", "Après") }
    assert_response :success
    assert_equal [ blob ], @publiee.recordable.reload.body.body.attachables

    # Un sgid d'un fichier qui n'est pas dans cette page ne s'attache pas.
    etranger = ActiveStorage::Blob.create_and_upload!(io: StringIO.new("secret"), filename: "secret.txt", content_type: "text/plain")
    ecrire :patch, "/pages/#{@publiee.id}", { body: %(<p>Autre</p><action-text-attachment sgid="#{etranger.attachable_sgid}"></action-text-attachment>) }
    assert_response :success
    assert_equal [], @publiee.recordable.reload.body.body.attachables
  end

  test "un texte avec une vidéo brute reste en lecture" do
    ActionText::RichText.where(record: @publiee.recordable).update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    connecter @admin
    get "/api/v1/my/playbook/pages/#{@publiee.id}/edit"
    edit = json["playbook_page_edit"]
    assert_not edit["corps"]["editable"]
    assert_nil edit["corps"]["source_html"]
  end

  test "un chapitre ou une page en lecture seule se refuse à l'écriture : 422 description_not_editable, body_not_editable" do
    ActionText::RichText.where(record: @publiee.recordable, name: "body").update_all(body: %(<p>Avant</p><video src="https://exemple.org/v.mp4"></video>))
    @chapitre.recordable.update!(description: "<p>Avant</p>")
    ActionText::RichText.where(record: @chapitre.recordable, name: "description").update_all(body: %(<p>Avant</p><iframe src="https://exemple.org"></iframe>))
    connecter @admin
    ecrire :patch, "/pages/#{@publiee.id}", { title: "Autre titre", body: "<p>Écrasé</p>" }
    assert_response :unprocessable_content
    assert_equal "body_not_editable", json.dig("error", "code")
    assert_includes @publiee.recordable.reload.body.to_s, "video"
    ecrire :patch, "/pages/#{@publiee.id}", { title: "Autre titre" }
    assert_response :success, "sans le champ body, la page se modifie"

    ecrire :patch, "/chapters/#{@chapitre.id}", { title: "Autre chapitre", description: "<p>Écrasé</p>" }
    assert_response :unprocessable_content
    assert_equal "description_not_editable", json.dig("error", "code")
    assert_equal "Notre gouvernance", @chapitre.reload.title, "rien n'est écrit"
    assert_includes @chapitre.recordable.reload.description.body.to_html, "iframe"
  end

  test "la corbeille : l'admin la lit et restaure, rien d'autre n'en sort" do
    @seconde.trash!
    connecter @admin
    get "/api/v1/my/playbook/trash"
    assert_response :success
    element = json.dig("playbook_trash", "elements").sole
    assert_equal({ "id" => @seconde.id, "titre" => "Nos rôles", "genre" => "Page", "chapitre" => "Notre gouvernance" }, element.except("supprime_le"))

    ecrire :post, "/trash/#{@publiee.id}/restore"
    assert_response :not_found, "une page vivante ne se restaure pas"
    ecrire :post, "/trash/#{@seconde.id}/restore"
    assert_response :success
    assert_equal "« Nos rôles » est restauré.", json["notice"]
    assert_equal "active", @seconde.reload.status
    assert_equal [], json.dig("playbook_trash", "elements")
  end

  test "même origine ; en prise d'identité, aucun geste d'écriture" do
    connecter @admin
    post "/api/v1/my/playbook/chapters", params: { title: "Sans origine" }, as: :json
    assert_response :forbidden
    assert_equal 1, Playbook.chapitres(@hub).count

    @admin.update!(superadmin: true)
    @chapitre.recordable.coauthorships.create!(user: @membre, granted_by: @admin)
    post network_impersonations_path, params: { user_id: @membre.id, hub_id: @hub.id }
    assert_equal @membre, ImpersonationSession.order(:id).last.target_user

    get "/api/v1/my/playbook/pages/#{@publiee.id}/edit"
    assert_response :success, "on lit le formulaire comme la personne"
    [ [ :post, "/chapters/#{@chapitre.id}/pages", { title: "Au nom d'un autre" } ],
      [ :patch, "/pages/#{@publiee.id}", { title: "Au nom d'un autre" } ],
      [ :patch, "/pages/#{@publiee.id}/move", { direction: "down" } ],
      [ :delete, "/pages/#{@publiee.id}", {} ] ].each do |verbe, chemin, params|
      ecrire verbe, chemin, params
      assert_response :forbidden
      assert_equal "impersonation_refused", json.dig("error", "code")
    end
    assert_equal "Prise de décision", @publiee.reload.title
    assert_equal "active", @publiee.status
  end

  test "isolation : rien d'un autre hub ; sans projecto : 403" do
    autre = hubs(:catalunya)
    autre.ensure_hq!(@admin)
    ailleurs = PlaybookChapter.compose!(hub: autre, creator: @admin, title: "Ailleurs")
    page_ailleurs = PlaybookPage.compose!(ailleurs, creator: @admin, title: "Page d'ailleurs", body: "<p>x</p>", status: "published")
    connecter @admin
    ecrire :patch, "/chapters/#{ailleurs.id}", { title: "Pirate" }
    assert_response :not_found
    ecrire :patch, "/pages/#{page_ailleurs.id}", { title: "Pirate" }
    assert_response :not_found
    ecrire :post, "/chapters/#{ailleurs.id}/pages", { title: "Pirate" }
    assert_response :not_found
    page_ailleurs.trash!
    ecrire :post, "/trash/#{page_ailleurs.id}/restore"
    assert_response :not_found
    assert_equal "Ailleurs", ailleurs.reload.title

    jeton = ApiToken.create!(user: @admin, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    post "/api/v1/my/playbook/chapters", params: { title: "Jeton" }, headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", json.dig("error", "code")
  end
end

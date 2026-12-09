require "test_helper"

# v2 : « Mes brouillons » (GET /api/v1/my/drafts) et la reprise d'un brouillon
# dans le composeur React de son genre (`draft_id`, `RepriseDeBrouillon`).
# Ce que ce banc gèle :
# - la liste : mes brouillons de tous mes hubs, le plus récent d'abord, jamais
#   ceux d'un autre ; chacun dit où le reprendre (composeur v2 quand sa
#   destination est dans un projet que la v2 ouvre, éditeur v1 sinon) ;
# - le composeur rouvre MON brouillon de CE tableau ou de CE dossier, 404 sinon ;
# - enregistrer met à jour le même brouillon (choix rejoués), programmer pose sa
#   date, publier passe par `Draft#publish!` et le brouillon disparaît.
class ApiMesBrouillonsTest < ActionDispatch::IntegrationTest
  ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    @projet = Current.set(user: @autre, hub: @hub) do
      p = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @autre, access: "invite_only")
      [ @autre, @moi ].each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @tableau = p.install_tool!(kind: "message_board", creator: @autre).root_recording
      @coffre = p.install_tool!(kind: "vault", creator: @autre).root_recording
      p
    end
    sign_in_as @moi
  end

  def brouillon(kind: "message", destination: @tableau, user: @moi, titre: "Compte rendu", **attrs)
    Draft.compose!(user: user, hub: @hub, kind: kind, destination: destination, title: titre, body: "<p>Le verger avance.</p>", **attrs)
  end

  def corps = JSON.parse(response.body)
  def ecrire(chemin, params) = post("/api/v1#{chemin}", params: params, headers: ORIGINE, as: :json)

  test "la liste : les miens, tous hubs, avec où les reprendre" do
    message = brouillon
    document = brouillon(kind: "document", destination: @coffre, titre: "Plan")
    sans_destination = @moi.drafts.create!(hub: @hub, kind: "message", title: "Ancien", body: "x")
    brouillon(user: @autre, titre: "Pas à moi")

    get "/api/v1/my/drafts"
    assert_response :success
    lignes = corps.dig("my_drafts", "brouillons").index_by { _1["id"] }
    assert_equal [ message.id, document.id, sans_destination.id ].sort, lignes.keys.sort
    assert_equal "/projets/#{@projet.id}/messages/nouveau?tableau=#{@tableau.id}&brouillon=#{message.id}", lignes[message.id]["url"]
    assert_equal "/projets/#{@projet.id}/documents/nouveau?dossier=#{@coffre.id}&brouillon=#{document.id}", lignes[document.id]["url"]
    assert_equal({ "project_id" => @projet.id, "project" => "Verger", "place" => @tableau.title }, lignes[message.id]["destination"])
    assert_equal [ false, "/ouvrir/brouillon/#{sans_destination.id}" ], lignes[sans_destination.id].values_at("v2", "url")
    assert_equal "Le verger avance.", lignes[message.id]["extrait"]
    assert_nil lignes[message.id]["share_url"], "pas de lien tant qu'il n'a pas été demandé"
    message.share!
    get "/api/v1/my/drafts"
    ligne = corps.dig("my_drafts", "brouillons").find { _1["id"] == message.id }
    assert_equal "/app/brouillons/partage/#{message.share_token}?hub=#{@hub.id}", ligne["share_url"]
  end

  test "le composeur de message rouvre MON brouillon de CE tableau ; 404 sinon" do
    mien = brouillon(notify: "none")
    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: mien.id }
    assert_response :success
    assert_equal [ mien.id, "Compte rendu", "none" ], corps.dig("message_composer", "draft").values_at("id", "title", "notify_mode")

    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: brouillon(user: @autre).id }
    assert_response :not_found
    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: brouillon(kind: "document", destination: @coffre).id }
    assert_response :not_found
  end

  test "enregistrer met à jour le même brouillon ; programmer pose sa date" do
    mien = brouillon
    assert_no_difference -> { Draft.count } do
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft",
                                                    title: "Compte rendu v2", body: "<p>Encore mieux.</p>", notify: "none")
    end
    assert_response :success
    mien.reload
    assert_equal [ "Compte rendu v2", "none" ], [ mien.title, mien.notify_mode ]
    assert_match "Encore mieux.", mien.body.to_plain_text

    quand = 3.days.from_now.change(hour: 9, min: 0)
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "schedule",
                                                  title: "Compte rendu v2", body: "<p>Encore mieux.</p>", publish_at: quand.strftime("%Y-%m-%dT%H:%M"))
    assert_response :success
    assert mien.reload.scheduled?
  end

  test "publier un message repris : Draft#publish!, le brouillon disparaît" do
    mien = brouillon
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "publish",
                                                  title: "Compte rendu final", body: "<p>Publié.</p>", notify: "none")
    assert_response :created
    message = Recording.find(corps.dig("message", "id"))
    assert_equal [ "Compte rendu final", @tableau.id, "Message" ], [ message.title, message.parent_id, message.recordable_type ]
    assert_not Draft.exists?(mien.id)
  end

  test "publier un document repris, dans son dossier" do
    mien = brouillon(kind: "document", destination: @coffre, titre: "Plan")
    get "/api/v1/my/projects/#{@projet.id}/documents/new", params: { vault_id: @coffre.id, draft_id: mien.id }
    assert_response :success
    assert_equal mien.id, corps.dig("document_composer", "draft", "id")

    ecrire("/my/projects/#{@projet.id}/documents", vault_id: @coffre.id, draft_id: mien.id, commit_action: "publish",
                                                   title: "Plan de plantation", body: "<p>Les haies.</p>")
    assert_response :created
    doc = Recording.find(corps.dig("document", "id"))
    assert_equal [ "Plan de plantation", @coffre.id ], [ doc.title, doc.parent_id ]
    assert_not Draft.exists?(mien.id)
  end

  test "reprendre le brouillon d'un autre : 404, rien ne bouge" do
    sien = brouillon(user: @autre)
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: sien.id, commit_action: "publish", title: "X", body: "<p>x</p>")
    assert_response :not_found
    assert Draft.exists?(sien.id)
  end

  # Paramètres forgés (#194, relecture sécurité) : jamais de 500.
  test "draft_id en liste ou en objet : 404, jamais 500 ; un id inconnu aussi" do
    mien = brouillon
    [ [ mien.id ], [ mien.id, mien.id ], { "id" => mien.id } ].each do |forge|
      get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: forge }
      assert_response :not_found, "GET draft_id=#{forge.inspect}"
      assert_no_difference -> { Draft.count } do
        assert_no_difference -> { Recording.count } do
          ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: forge, commit_action: "publish", title: "X", body: "<p>x</p>")
        end
      end
      assert_response :not_found, "POST draft_id=#{forge.inspect}"
    end
    get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: "0" }
    assert_response :not_found
  end

  test "notify_user_ids forgés : seuls les identifiants scalaires comptent" do
    mien = brouillon
    [ { "a" => 1 }, [ { "a" => 1 }, [ 2 ], @autre.id.to_s ] ].each do |forge|
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft",
                                                    title: "T", body: "<p>x</p>", notify: "selected", notify_user_ids: forge)
      assert_response :success, "notify_user_ids=#{forge.inspect}"
    end
    assert_equal [ @autre.id ], mien.reload.notify_user_ids
  end

  test "catégorie forgée en objet : ignorée, pas de 500" do
    mien = brouillon
    ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "draft",
                                                  title: "T", body: "<p>x</p>", category_id: { "id" => 1 })
    assert_response :success
    assert_nil mien.reload.message_category_id
  end

  test "titre, corps ou date qui ne sont pas du texte : 422 sur le champ, le brouillon ne bouge pas" do
    mien = brouillon
    { title: [ "a" ], body: { "x" => "y" }, publish_at: [ "2030-01-01T09:00" ] }.each do |champ, forge|
      valides = { title: "T", body: "<p>x</p>", publish_at: 3.days.from_now.strftime("%Y-%m-%dT%H:%M") }
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: mien.id, commit_action: "schedule", **valides, champ => forge)
      assert_response :unprocessable_content, champ.to_s
      assert_equal [ "invalid", champ.to_s ], corps.fetch("error").values_at("code", "field")
    end
    assert_equal [ "Compte rendu", false ], [ mien.reload.title, mien.scheduled? ]
  end

  # #194, relecture parité : un corps que l'éditeur React ne relit pas reste en v1.
  test "un brouillon avec une pièce jointe ou un filet : lien v1, et le composeur v2 refuse de le rouvrir (404)" do
    blob = ActiveStorage::Blob.create_and_upload!(io: file_fixture("avatar.png").open, filename: "plan.png", content_type: "image/png")
    joint = brouillon(titre: "Avec plan")
    joint.update!(body: %(<p>Voici :</p><action-text-attachment sgid="#{blob.attachable_sgid}"></action-text-attachment>))
    filet = brouillon(titre: "Avec filet")
    filet.update!(body: "<p>Avant</p><hr><p>Après</p>")
    simple = brouillon(titre: "Simple")

    get "/api/v1/my/drafts"
    lignes = corps.dig("my_drafts", "brouillons").index_by { _1["id"] }
    [ joint, filet ].each do |d|
      assert_equal [ false, "/ouvrir/brouillon/#{d.id}" ], lignes[d.id].values_at("v2", "url"), d.title
    end
    assert_equal true, lignes[simple.id]["v2"]

    [ joint, filet ].each do |d|
      get "/api/v1/my/projects/#{@projet.id}/messages/new", params: { board_id: @tableau.id, draft_id: d.id }
      assert_response :not_found, d.title
      avant = d.reload.body.body.to_html
      ecrire("/my/projects/#{@projet.id}/messages", board_id: @tableau.id, draft_id: d.id, commit_action: "draft", title: "X", body: "<p>dépouillé</p>")
      assert_response :not_found, d.title
      assert_equal avant, d.reload.body.body.to_html, "#{d.title} : le corps ne bouge pas"
    end
  end
end

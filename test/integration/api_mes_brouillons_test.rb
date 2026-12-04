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
end

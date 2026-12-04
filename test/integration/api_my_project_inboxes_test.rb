require "test_helper"

# v2, les « Transferts d'e-mails » d'un projet :
#   GET /api/v1/my/projects/:project_id/inboxes/:id          (la liste)
#   GET /api/v1/my/projects/:project_id/inbox_forwards/:id   (le lecteur)
# Ce que ce banc gèle :
# - la liste dit l'adresse de transfert et chaque e-mail (expéditeur, extrait,
#   transféré par, nombre de commentaires), le plus récent d'abord ;
# - le lecteur rend le corps, l'expéditeur, les pièces jointes et le fil ;
#   l'ouvrir le marque lu ; « répondre » n'est offert qu'à qui écrit au projet
#   et quand l'expéditeur est connu ;
# - hors du projet, à la corbeille, outil éteint dans le hub, ou projet d'un
#   hub qui n'est pas le mien : 404, comme en v1.
class ApiMyProjectInboxesTest < ActionDispatch::IntegrationTest
  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    memberships(:one_wallonie).update_column(:role, "member")
    sign_in_as @moi
    @projet = projet("Cercle IT")
  end

  def projet(nom, membres: [ @moi ], hub: @hub)
    Current.set(user: @autre, hub: hub) do
      p = Project.create!(hub: hub, name: nom, kind: "circle", creator: @autre, access: "invite_only")
      ([ @autre ] + membres).uniq.each { |m| p.project_memberships.find_or_create_by!(user: m) }
      @inbox = p.install_tool!(kind: "inbox", name: "Transferts", creator: @autre).root_recording
      p
    end
  end

  def transfert(titre, from_name: "Client Fictif", from_email: "client@exemple.org", corps: "Bonjour, voici le devis.", inbox: @inbox)
    Current.set(user: @autre, hub: inbox.bucket.hub) do
      Recording.compose!(bucket: inbox.bucket, creator: @autre, parent: inbox,
                         recordable: InboxForward.new(from_name: from_name, from_email: from_email, subject: titre, body: corps),
                         title: titre)
    end
  end

  def liste(p = @projet, inbox = @inbox)
    get "/api/v1/my/projects/#{p.id}/inboxes/#{inbox.id}"
    JSON.parse(response.body)["project_inbox"]
  end

  def lecteur(f, p = @projet)
    get "/api/v1/my/projects/#{p.id}/inbox_forwards/#{f.id}"
    JSON.parse(response.body)["project_inbox_forward"]
  end

  test "la liste : l'adresse de transfert, puis chaque e-mail, le plus récent d'abord" do
    ancien = transfert("Devis haie fruitière")
    ancien.update_column(:created_at, 2.days.ago)
    recent = transfert("Plan de la forêt comestible", from_name: nil, corps: "Le plan " + ("long " * 60))
    Current.set(user: @moi, hub: @hub) { recent.comment!(creator: @moi, body: "Vu.") }

    donnees = liste
    assert_response :success
    assert_equal @inbox.recordable.inbound_address, donnees.dig("inbox", "address")
    assert_equal [ recent.id, ancien.id ], donnees["forwards"].map { _1["id"] }
    premier = donnees["forwards"].first
    assert_equal "client@exemple.org", premier["from"]
    assert_equal @autre.display_name, premier["forwarded_by"]
    assert_equal 1, premier["comments_count"]
    assert_operator premier["snippet"].length, :<=, ProjectInbox::SNIPPET_LENGTH
    assert_equal "Client Fictif", donnees["forwards"].last["from"]
    assert_equal true, donnees.dig("project", "writable")
  end

  test "le lecteur : corps, expéditeur, pièces jointes, fil, et l'ouvrir le marque lu" do
    f = transfert("Devis haie fruitière")
    f.recordable.attachments.attach(io: StringIO.new("devis"), filename: "devis.pdf", content_type: "application/pdf")
    Current.set(user: @autre, hub: @hub) { f.comment!(creator: @autre, body: "À regarder.") }

    assert_difference -> { f.reads.where(user: @moi).count }, 1 do
      donnees = lecteur(f)
      assert_response :success
      fw = donnees["forward"]
      assert_equal "Devis haie fruitière", fw["title"]
      assert_equal "Client Fictif", fw["from_name"]
      assert_equal "client@exemple.org", fw["from_email"]
      assert_includes fw["body_html"], "voici le devis"
      assert_equal [ "devis.pdf" ], fw["attachments"].map { _1["name"] }
      assert_match %r{/rails/active_storage/}, fw["attachments"].first["url"]
      assert_equal @inbox.id, donnees.dig("inbox", "id")
      assert_equal true, donnees["can_reply"]
      assert_equal [ "internal" ], donnees["commentaires"].map { _1["nature"] }
    end
  end

  test "répondre n'est offert ni sans expéditeur connu, ni à qui lit seulement" do
    sans = transfert("Sans adresse", from_email: nil)
    assert_equal false, lecteur(sans)["can_reply"]

    lu = projet("Standard fermé", membres: [])
    f = transfert("Devis")
    donnees = lecteur(f, lu)
    assert_response :success
    assert_equal false, donnees["can_reply"]
    assert_equal false, donnees.dig("project", "writable")
  end

  test "la réponse à l'expéditeur passe par la spine, avec kind reply" do
    f = transfert("Devis")
    assert_emails 1 do
      post "/api/v1/recordings/#{f.id}/comments", params: { body: "<div>Voici le devis corrigé.</div>", kind: "reply" },
                                                  headers: { "X-Hub-Id" => @hub.id.to_s, "Origin" => "http://www.example.com" }, as: :json
    end
    assert_response :created
    assert_equal [ "reply" ], lecteur(f)["commentaires"].map { _1["nature"] }
  end

  test "hors du projet, à la corbeille, ou hub étranger : 404" do
    f = transfert("Devis")
    inbox = @inbox
    ailleurs = projet("Autre cercle")
    get "/api/v1/my/projects/#{ailleurs.id}/inboxes/#{inbox.id}"
    assert_response :not_found
    get "/api/v1/my/projects/#{ailleurs.id}/inbox_forwards/#{f.id}"
    assert_response :not_found

    secret = projet("Secret", hub: hubs(:catalunya), membres: [])
    g = transfert("Secret")
    memberships(:one_catalunya).delete
    get "/api/v1/my/projects/#{secret.id}/inbox_forwards/#{g.id}"
    assert_response :not_found
    get "/api/v1/my/projects/#{secret.id}/inboxes/#{@inbox.id}"
    assert_response :not_found

    f.update_column(:status, "trashed")
    get "/api/v1/my/projects/#{@projet.id}/inbox_forwards/#{f.id}"
    assert_response :not_found
    assert_not_includes liste(@projet, inbox)["forwards"].map { _1["id"] }, f.id
  end

  test "un outil Transferts éteint dans le hub répond 404" do
    f = transfert("Devis")
    @hub.update!(disabled_tools: [ "inbox" ])
    get "/api/v1/my/projects/#{@projet.id}/inbox_forwards/#{f.id}"
    assert_response :not_found
    get "/api/v1/my/projects/#{@projet.id}/inboxes/#{@inbox.id}"
    assert_response :not_found
  end
end

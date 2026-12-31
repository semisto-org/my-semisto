require "test_helper"

# v2, le bloc « À lire » de l'accueil des projets (GET /api/v1/my/reading-queue).
# La file est celle de la v1 (`ReadingQueue`, `home_to_read_test` pour l'écran v1) : ce banc
# garde sa forme JSON et ses règles à travers l'API.
#   - rien à lire : zéro ligne, zéro total ;
#   - une conversation et un salon avec du nouveau : leurs lignes (id de la conversation, id du
#     RECORDING du salon, compte, auteur, extrait) ;
#   - une sourdine retire la ligne ;
#   - le hub est celui de X-Hub-Id : rien d'un autre hub ne fuit ; un hub qui n'est pas le mien
#     est refusé ;
#   - huit lignes au plus par liste, le reste dit dans `*_autres` ; le plus récent en tête ;
#   - sans texte (un fichier partagé), l'extrait est nul et le contenu du fichier ne fuit jamais
#     (l'écran dit « a partagé un fichier », `ALire.test.tsx`) ;
#   - le coût ne suit pas le nombre de lignes (aucun N+1) ;
#   - sans session 401 ; un jeton sans `projecto` 403.
class ApiMyReadingQueueTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @me = users(:one)
    @other_one = users(:two)
    [ @me, @other_one ].each { |u| Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" } }
    sign_in_as @me
  end

  def projet(name = "Chantier", hub: @hub)
    p = Project.create!(hub: hub, name: name, kind: "circle", creator: @other_one)
    p.project_memberships.create!(user: @other_one)
    p.project_memberships.create!(user: @me).update_column(:created_at, 3.days.ago)
    p
  end

  def salon(p, nom: "Chat")
    tool = p.install_tool!(kind: "campfire", name: nom, creator: @other_one)
    tool.update!(settings: { "auto_subscribe" => false })
    tool.root_recording.subscriptions.destroy_all
    tool.root_recording
  end

  def ligne(recording, corps: "Coucou")
    recording.recordable.lines.create!(creator: @other_one, body: corps)
  end

  def groupe(name, hub: @hub)
    conv = PingConversation.create!(hub: hub, name: name)
    [ @me, @other_one ].each { |u| conv.ping_participants.create!(user: u) }
    conv
  end

  def poster(conv, corps: "Tu as vu ?")
    conv.ping_messages.create!(creator: @other_one, body: corps)
  end

  def query_count
    n = 0
    subscription = ActiveSupport::Notifications.subscribe("sql.active_record") do |*, charge|
      next if charge[:name] == "SCHEMA"
      next if charge[:sql].to_s.match?(/\A\s*(BEGIN|COMMIT|ROLLBACK|SAVEPOINT|RELEASE)/i)

      n += 1
    end
    yield
    n
  ensure
    ActiveSupport::Notifications.unsubscribe(subscription)
  end

  def read(**headers)
    get "/api/v1/my/reading-queue", headers: { "X-Hub-Id" => @hub.id.to_s }.merge(headers)
    assert_response :success
    JSON.parse(response.body)["reading_queue"]
  end

  test "rien à lire : aucune ligne" do
    f = read
    assert_equal 0, f["total"]
    assert_equal [], f["conversations"]
    assert_equal [], f["salons"]
    assert_equal @hub.id, f.dig("hub", "id")
  end

  test "une conversation et un salon avec du nouveau remontent avec leur compte, leur auteur et leur extrait" do
    p = projet("Verger des Sources")
    s = salon(p)
    2.times { ligne(s, corps: "On plante samedi ?") }
    conv = groupe("Les jardiniers")
    poster(conv, corps: "Tu as vu le devis ?")

    f = read
    assert_equal 2, f["total"]
    c = f["conversations"].sole
    assert_equal conv.id, c["id"]
    assert_equal "Les jardiniers", c["nom"]
    assert_equal 1, c["non_lus"]
    assert_equal "Tu as vu le devis ?", c["extrait"]
    assert_equal @other_one.display_name, c["auteur"]
    assert_equal [ @other_one.id ], c["participants"].map { _1["id"] }
    assert c["groupe"]
    sl = f["salons"].sole
    assert_equal s.id, sl["id"], "l'id d'un salon est celui de son recording"
    assert_equal({ "id" => p.id, "name" => "Verger des Sources" }, sl["projet"])
    assert_equal 2, sl["non_lus"]
    assert_equal "On plante samedi ?", sl["extrait"]
  end

  test "un salon en sourdine ne s'invite pas dans « À lire »" do
    s = salon(projet)
    ligne(s)
    assert_equal 1, read["salons"].size

    ChannelMute.create!(user: @me, channel: s.recordable)
    f = read
    assert_equal [], f["salons"]
    assert_equal 0, f["total"]
  end

  test "huit lignes au plus par liste, le reste est compté" do
    10.times { |i| poster(groupe("Groupe #{i}")) }
    f = read
    assert_equal ReadingQueue::LIMIT, f["conversations"].size
    assert_equal 2, f["conversations_autres"]
    assert_equal 10, f["total"]
  end

  test "l'ordre suit le dernier message : le plus récent en tête" do
    10.times { |i| poster(groupe("Groupe #{i}"), corps: "Message #{i}").update_column(:created_at, i.minutes.ago) }
    f = read
    assert_equal "Groupe 0", f["conversations"].first["nom"], "le plus récent en tête"
    assert_equal %w[Groupe\ 0 Groupe\ 1 Groupe\ 2], f["conversations"].first(3).map { _1["nom"] }
  end

  test "sans texte, l'extrait est nul et le contenu du fichier ne fuit jamais" do
    conv = groupe("Devis serre")
    m = conv.ping_messages.new(creator: @other_one)
    m.files.attach(io: StringIO.new("secret du fichier"), filename: "notes.txt", content_type: "text/plain")
    m.save!

    f = read
    assert_nil f["conversations"].sole["extrait"]
    assert_not_includes response.body, "secret du fichier"
  end

  test "aucun N+1 : passer de 3 à 16 lignes ne coûte pas treize requêtes de plus" do
    2.times { |i| poster(groupe("Petit #{i}")) }
    ligne(salon(projet("Petit chat")))
    read # préchauffage : schéma chargé
    small = query_count { read }

    6.times { |i| poster(groupe("Encore #{i}")) }
    7.times { |i| ligne(salon(projet("Chat #{i}")), corps: "L#{i}") }
    large = query_count { read }

    assert_operator large - small, :<=, 12, "le coût ne doit pas suivre le nombre de lignes"
  end

  test "le hub est celui de X-Hub-Id : rien d'un autre hub ne fuit" do
    elsewhere = hubs(:catalunya)
    Membership.find_or_create_by!(user: @me, hub: elsewhere) { |m| m.role = "member" }
    Membership.find_or_create_by!(user: @other_one, hub: elsewhere) { |m| m.role = "member" }
    poster(groupe("Wallonie seulement"))
    secret = PingConversation.create!(hub: elsewhere, name: "Huerta secrète")
    [ @me, @other_one ].each { |u| secret.ping_participants.create!(user: u) }
    poster(secret, corps: "Con mucho gusto")

    at_us = read("X-Hub-Id" => @hub.id.to_s)
    assert_equal [ "Wallonie seulement" ], at_us["conversations"].map { _1["nom"] }
    assert_not_includes response.body, "Huerta"

    at_them = read("X-Hub-Id" => elsewhere.id.to_s)
    assert_equal [ "Huerta secrète" ], at_them["conversations"].map { _1["nom"] }
    assert_not_includes response.body, "Wallonie seulement"
  end

  test "un hub dont je ne suis pas membre est refusé" do
    elsewhere = hubs(:catalunya)
    memberships(:one_catalunya).delete
    get "/api/v1/my/reading-queue", headers: { "X-Hub-Id" => elsewhere.id.to_s }
    assert_includes [ 403, 404, 422 ], response.status
  end

  test "sans session : 401" do
    reset!
    get "/api/v1/my/reading-queue"
    assert_response :unauthorized
  end

  test "un jeton Bearer sans le scope projecto : 403" do
    reset!
    token = ApiToken.create!(user: @me, hub: @hub, name: "test", scopes: %w[network]).raw_token
    get "/api/v1/my/reading-queue", headers: { "Authorization" => "Bearer #{token}" }
    assert_response :forbidden
  end
end

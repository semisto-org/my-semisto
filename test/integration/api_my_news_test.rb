require "test_helper"

# v2, une nouvelle du mois en entier (GET /api/v1/my/news/:id), jumelle de
# l'écran My Semisto `MySemisto::NouvellesController#show` : seules les
# nouvelles des QG des hubs de la personne se lisent, sinon 404. L'accueil
# membre v2 y mène (« Lire la suite »). Personnes et textes fictifs.
class ApiMyNewsTest < ActionDispatch::IntegrationTest
  setup do
    @hub = hubs(:wallonie)
    @moi = users(:one)
    Membership.find_or_create_by!(user: @moi, hub: @hub) { |m| m.role = "member" }
  end

  def nouvelle(titre, corps, categorie: "Nouvelles du mois", hub: @hub)
    qg = hub.ensure_hq!(@moi)
    board = (qg.tools.find_by(kind: "message_board") || qg.install_tool!(kind: "message_board", name: "Fil", creator: @moi)).root_recording
    cat = MessageCategory.find_by(bucket: qg, name: categorie) || MessageCategory.append(qg, { name: categorie }, by: MessageCategory::SYSTEME)
    rec = Recording.compose!(bucket: qg, creator: @moi, parent: board, recordable: Message.new(body: corps), title: titre)
    rec.recordable.categorize!(cat)
    rec
  end

  def body = JSON.parse(response.body)

  test "the whole message, as the screen writes it; the member home leads to its v2 page" do
    longue = nouvelle("Octobre en forêt", "<p>#{"Les plantations commencent au verger. " * 40}</p><p>Fin du message.</p>")
    sign_in_as @moi
    get "/api/v1/my/news/#{longue.id}"
    assert_response :success
    news = body["my_news"]
    assert_equal [ longue.id, "Octobre en forêt", longue.created_at.to_date.iso8601 ], news.values_at("id", "title", "published_on")
    assert_equal I18n.t("accueils.membre.nouvelles.par", date: I18n.l(longue.created_at.to_date, format: "%-d %B %Y"), auteur: @moi.display_name), news["byline"]
    assert_match "Fin du message.", news["body_html"]

    get "/api/v1/my/member_home"
    assert_equal "/app/news/#{longue.id}", body.dig("member_home", "nouvelles", "lien")
  end

  test "another hub's news, another category, a trashed message: 404" do
    ailleurs = Hub.create!(name: "Semisto Ailleurs", slug: "ailleurs-api-news", currency: "EUR")
    hors = nouvelle("Nouvelles d'un autre hub", "<p>Ailleurs.</p>", hub: ailleurs)
    autre = nouvelle("Ordre du jour du CA", "<p>Interne.</p>", categorie: "Annonce")
    jetee = nouvelle("Septembre", "<p>Récolte.</p>")
    jetee.update!(status: "trashed")
    sign_in_as @moi
    [ hors, autre, jetee ].each do |rec|
      get "/api/v1/my/news/#{rec.id}"
      assert_response :not_found
      assert_equal "not_found", body.dig("error", "code")
    end
  end

  test "a token needs the member-space scope; 401 without a session" do
    rec = nouvelle("Octobre en forêt", "<p>Court.</p>")
    get "/api/v1/my/news/#{rec.id}"
    assert_response :unauthorized
    token = ApiToken.create!(user: @moi, hub: @hub, name: "essai", scopes: [ "financio" ])
    get "/api/v1/my/news/#{rec.id}", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end
end

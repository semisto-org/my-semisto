require "test_helper"

# v2, « Mes boosts » (GET /api/v1/my/boosts, PATCH /api/v1/my/boosts/notifications),
# d'après la v1 /boosts (ISC-188/189, #1040). Ce que ce banc gèle :
# - les boosts des AUTRES sur ce que j'ai créé, jamais les miens, jamais ceux
#   d'un autre hub ;
# - une journée par date, la plus récente d'abord, et une carte par élément
#   boosté qui porte tous ses boosts ;
# - la carte nomme l'élément (type, titre, extrait) et y mène : la page React
#   d'un message, la v1 d'une ligne de chat ; un élément jeté n'a plus de lien ;
# - le réglage « toutes les 3 h » se lit et se règle ;
# - la même liste que l'écran v1 ; sans `projecto` : 403 ; sans session : 401.
class ApiMyBoostsTest < ActionDispatch::IntegrationTest
  include ActiveSupport::Testing::TimeHelpers

  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @me = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @me
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @me)
    @projet.project_memberships.create!(user: @me)
    @projet.project_memberships.create!(user: @other_one)
    @third_one = User.create!(email_address: "noe@exemple.org", password: "password", first_name: "Noé", last_name: "Dubois")
    Membership.create!(user: @third_one, hub: @hub, role: "member")
    @projet.project_memberships.create!(user: @third_one)
    @table = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @me).root_recording
  end

  def a_message(title, par: @me, corps: "Le verger est planté.")
    Recording.compose!(bucket: @projet, creator: par, parent: @table, recordable: Message.new(body: corps), title: title)
  end

  def booster(target, par: @other_one, contenu: "🎉", il_y_a: 1.hour)
    target.boost!(booster: par, content: contenu).tap { |b| b.update_columns(created_at: il_y_a.ago) }
  end

  def read
    get "/api/v1/my/boosts"
    assert_response :success
    JSON.parse(response.body)["my_boosts"]
  end

  # L'horloge est figée à midi à Bruxelles : « il y a 1 h » et « il y a 2 h » ne
  # peuvent plus franchir minuit local (sans ça, entre 0 h et 2 h à Bruxelles,
  # les boosts tombaient la veille et le test n'attendait plus « aujourd'hui »).
  test "une carte par élément boosté, ses boosts dedans, une journée par date, la plus récente d'abord" do
    travel_to Time.zone.local(2026, 12, 8, 12, 0) do
      check_one_card_per_element_and_one_day_per_date
    end
  end

  # Le jour est celui de l'app (Europe/Brussels), pas celui de l'UTC : à 23 h 30
  # UTC il est déjà 0 h 30 le lendemain à Bruxelles.
  test "les journées suivent le fuseau de l'app : 23 h 30 UTC est déjà le lendemain à Bruxelles" do
    travel_to Time.utc(2026, 12, 8, 23, 30) do
      announcement = a_message("Annonce du verger")
      booster(announcement, contenu: "🎉", il_y_a: 10.minutes)
      booster(announcement, par: @third_one, contenu: "Bravo", il_y_a: 40.minutes)

      days = read["days"]
      assert_equal "2026-12-09", Time.zone.today.to_s
      assert_equal [ "2026-12-09", "2026-12-08" ], days.map { |j| j["date"] }
      assert_equal Time.zone.today.to_s, days.first["date"]
      assert_equal I18n.l(Time.zone.today, format: :long), days.first["label"]
      assert_equal [ "🎉" ], days.first["cards"].sole["boosts"].map { |b| b["content"] }
      assert_equal [ "Bravo" ], days.last["cards"].sole["boosts"].map { |b| b["content"] }
    end
  end

  def check_one_card_per_element_and_one_day_per_date
    announcement = a_message("Annonce du verger")
    old = a_message("Vieille nouvelle")
    booster(announcement, contenu: "🎉", il_y_a: 1.hour)
    booster(announcement, par: @third_one, contenu: "Bravo", il_y_a: 2.hours)
    booster(old, contenu: "👍", il_y_a: 3.days)

    days = read["days"]
    assert_equal 2, days.size
    assert_equal Date.current.to_s, days.first["date"]
    assert_equal I18n.l(Date.current, format: :long), days.first["label"]
    card = days.first["cards"].sole
    assert_equal "Annonce du verger", card["title"]
    assert_equal "Le verger est planté.", card["excerpt"]
    assert_equal({ "app" => "/projects/#{@projet.id}/messages/#{announcement.id}" }, card["lien"])
    assert_equal [ "🎉", "Bravo" ], card["boosts"].map { |b| b["content"] }
    assert_equal @other_one.full_name, card["boosts"].first.dig("booster", "name")
    assert_equal "Vieille nouvelle", days.last["cards"].sole["title"]
  end

  test "jamais mes propres boosts, jamais ce que d'autres ont créé, jamais un autre hub" do
    mine = a_message("Le mien")
    booster(mine, par: @me, contenu: "moi")
    own = a_message("Le sien", par: @other_one)
    booster(own, par: @third_one)
    assert_empty read["days"]
  end

  test "une ligne de chat mène à son salon dans la v1 ; un élément jeté n'a plus de lien" do
    channel = @projet.install_tool!(kind: "campfire", name: "Salon", creator: @me).root_recording
    row = channel.recordable.lines.create!(creator: @me, body: "On se voit à 14 h ?")
    row.boosts.create!(booster: @other_one, content: "👍")
    discarded = a_message("Jeté")
    booster(discarded)
    discarded.update!(status: "trashed")

    cards = read["days"].flat_map { |j| j["cards"] }
    chat = cards.find { |c| c["excerpt"] == "On se voit à 14 h ?" }
    assert chat["lien"]["v1"].present?, "une ligne de chat n'a pas d'écran React : la v1"
    the_discarded = cards.find { |c| c["title"] == "Jeté" }
    assert_nil the_discarded["lien"]
  end

  test "la même liste que l'écran v1" do
    announcement = a_message("Annonce du verger")
    booster(announcement)
    titles = read["days"].flat_map { |j| j["cards"].map { |c| c["title"] } }
    get boosts_path(ancienne: 1)
    assert_select "[data-testid=boost-card]", count: titles.size
    titles.each { |t| assert_select "[data-testid=boost-card-link]", text: t }
  end

  test "le réglage « toutes les 3 h » se lit et se règle" do
    assert_equal false, read["notify"]
    patch "/api/v1/my/boosts/notifications", params: { enabled: true }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("my_boosts_notifications", "enabled")
    assert @me.reload.boost_notifications?
    assert_equal true, read["notify"]
    patch "/api/v1/my/boosts/notifications", params: { enabled: false }, headers: ORIGIN, as: :json
    assert_not @me.reload.boost_notifications?
    patch "/api/v1/my/boosts/notifications", params: { enabled: "peut-être" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
  end

  test "un jeton sans projecto : 403 ; sans session : 401" do
    token = ApiToken.create!(user: @me, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/boosts", headers: { "Authorization" => "Bearer #{token.raw_token}" }
    assert_response :forbidden
    patch "/api/v1/my/boosts/notifications", params: { enabled: true }, headers: { "Authorization" => "Bearer #{token.raw_token}" }, as: :json
    assert_response :forbidden
    assert_not @me.reload.boost_notifications?
    delete session_path
    get "/api/v1/my/boosts"
    assert_response :unauthorized
  end
end

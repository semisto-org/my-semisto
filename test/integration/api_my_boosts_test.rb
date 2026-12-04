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
  ORIGIN = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @moi = users(:one)
    @autre = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @moi
    post switch_hub_path(@hub)
    @projet = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @moi)
    @projet.project_memberships.create!(user: @moi)
    @projet.project_memberships.create!(user: @autre)
    @troisieme = User.create!(email_address: "noe@exemple.org", password: "password", first_name: "Noé", last_name: "Dubois")
    Membership.create!(user: @troisieme, hub: @hub, role: "member")
    @projet.project_memberships.create!(user: @troisieme)
    @tableau = @projet.install_tool!(kind: "message_board", name: "Annonces", creator: @moi).root_recording
  end

  def un_message(titre, par: @moi, corps: "Le verger est planté.")
    Recording.compose!(bucket: @projet, creator: par, parent: @tableau, recordable: Message.new(body: corps), title: titre)
  end

  def booster(cible, par: @autre, contenu: "🎉", il_y_a: 1.hour)
    cible.boost!(booster: par, content: contenu).tap { |b| b.update_columns(created_at: il_y_a.ago) }
  end

  def lire
    get "/api/v1/my/boosts"
    assert_response :success
    JSON.parse(response.body)["my_boosts"]
  end

  test "une carte par élément boosté, ses boosts dedans, une journée par date, la plus récente d'abord" do
    annonce = un_message("Annonce du verger")
    vieille = un_message("Vieille nouvelle")
    booster(annonce, contenu: "🎉", il_y_a: 1.hour)
    booster(annonce, par: @troisieme, contenu: "Bravo", il_y_a: 2.hours)
    booster(vieille, contenu: "👍", il_y_a: 3.days)

    jours = lire["days"]
    assert_equal 2, jours.size
    assert_equal Date.current.to_s, jours.first["date"]
    assert_equal I18n.l(Date.current, format: :long), jours.first["label"]
    carte = jours.first["cards"].sole
    assert_equal "Annonce du verger", carte["title"]
    assert_equal "Le verger est planté.", carte["excerpt"]
    assert_equal({ "app" => "/projets/#{@projet.id}/messages/#{annonce.id}" }, carte["lien"])
    assert_equal [ "🎉", "Bravo" ], carte["boosts"].map { |b| b["content"] }
    assert_equal @autre.full_name, carte["boosts"].first.dig("booster", "name")
    assert_equal "Vieille nouvelle", jours.last["cards"].sole["title"]
  end

  test "jamais mes propres boosts, jamais ce que d'autres ont créé, jamais un autre hub" do
    mien = un_message("Le mien")
    booster(mien, par: @moi, contenu: "moi")
    sien = un_message("Le sien", par: @autre)
    booster(sien, par: @troisieme)
    assert_empty lire["days"]
  end

  test "une ligne de chat mène à son salon dans la v1 ; un élément jeté n'a plus de lien" do
    salon = @projet.install_tool!(kind: "campfire", name: "Salon", creator: @moi).root_recording
    ligne = salon.recordable.lines.create!(creator: @moi, body: "On se voit à 14 h ?")
    ligne.boosts.create!(booster: @autre, content: "👍")
    jete = un_message("Jeté")
    booster(jete)
    jete.update!(status: "trashed")

    cartes = lire["days"].flat_map { |j| j["cards"] }
    chat = cartes.find { |c| c["excerpt"] == "On se voit à 14 h ?" }
    assert chat["lien"]["v1"].present?, "une ligne de chat n'a pas d'écran React : la v1"
    jetee = cartes.find { |c| c["title"] == "Jeté" }
    assert_nil jetee["lien"]
  end

  test "la même liste que l'écran v1" do
    annonce = un_message("Annonce du verger")
    booster(annonce)
    titres = lire["days"].flat_map { |j| j["cards"].map { |c| c["title"] } }
    get boosts_path
    assert_select "[data-testid=boost-card]", count: titres.size
    titres.each { |t| assert_select "[data-testid=boost-card-link]", text: t }
  end

  test "le réglage « toutes les 3 h » se lit et se règle" do
    assert_equal false, lire["notify"]
    patch "/api/v1/my/boosts/notifications", params: { enabled: true }, headers: ORIGIN, as: :json
    assert_response :success
    assert_equal true, JSON.parse(response.body).dig("my_boosts_notifications", "enabled")
    assert @moi.reload.boost_notifications?
    assert_equal true, lire["notify"]
    patch "/api/v1/my/boosts/notifications", params: { enabled: false }, headers: ORIGIN, as: :json
    assert_not @moi.reload.boost_notifications?
    patch "/api/v1/my/boosts/notifications", params: { enabled: "peut-être" }, headers: ORIGIN, as: :json
    assert_response :unprocessable_content
  end

  test "un jeton sans projecto : 403 ; sans session : 401" do
    jeton = ApiToken.create!(user: @moi, hub: @hub, name: "sans-projecto", scopes: %w[academio])
    get "/api/v1/my/boosts", headers: { "Authorization" => "Bearer #{jeton.raw_token}" }
    assert_response :forbidden
    patch "/api/v1/my/boosts/notifications", params: { enabled: true }, headers: { "Authorization" => "Bearer #{jeton.raw_token}" }, as: :json
    assert_response :forbidden
    assert_not @moi.reload.boost_notifications?
    delete session_path
    get "/api/v1/my/boosts"
    assert_response :unauthorized
  end
end

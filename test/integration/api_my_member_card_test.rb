require "test_helper"

# v2, « Ma carte de membre » (GET/PATCH /api/v1/my/card), jumelle de l'écran
# My Semisto `MySemisto::MemberCardController`. Ce que ce banc gèle :
# - le recto et le verso viennent de `MySemisto::MemberCard` : statut, année,
#   numéro, hubs, cotisation, tampons ; le QR seulement pour un membre de
#   l'annuaire (vers sa fiche du portail), les Semos seulement portefeuille ouvert ;
# - « À ton image » : plante, fruit, phrase (sans guillemets, 90 caractères au
#   plus), ce que montre le verso ; un choix hors liste est refusé au champ ;
# - réservé aux membres de l'association (403 not_a_member), 404 sans fiche ;
#   la prise d'identité lit la carte sans pouvoir la changer.
# Personnes fictives.
class ApiMyMemberCardTest < ActionDispatch::IntegrationTest
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @member = @user.member
    @hub = hubs(:wallonie)
    unless @member.asbl_member?
      MemberEnrollment.create!(member: @member, hub: @hub, structure: structures(:semisto_asbl), status: "active", joined_on: 1.year.ago.to_date)
    end
    @member.update!(name: "Camille Essai", visible_in_directory: true, card_plant: "pommier", card_fruit: "plum", card_phrase: nil)
    sign_in_as @user
  end

  def body = JSON.parse(response.body)
  def ecrire(params) = patch("/api/v1/my/card", params: params, headers: MEME_ORIGINE, as: :json)

  def lire
    get "/api/v1/my/card"
    assert_response :success
    body["member_card"]
  end

  test "la carte : recto, verso, QR vers la fiche du portail, et les choix « À ton image »" do
    c = lire
    card = MySemisto::MemberCard.new(@member)
    assert_equal "Camille Essai", c["name"]
    assert_equal "CE", c["initials"]
    assert_equal I18n.t(card.effectif? ? "my_semisto.card.effectif" : "my_semisto.card.adherent"), c["status"]
    assert_equal I18n.t("my_semisto.card.number", number: card.number), c["number"]
    assert_equal card.hubs.map(&:name), c["hubs"]
    assert_includes c["qr_svg"], "<svg"
    assert_includes c["qr_svg"], 'fill="currentColor"'
    assert_equal MySemisto::MemberCard::PLANTS, c["choices"]["plants"].map { _1["key"] }
    assert_equal I18n.t("my_semisto.card.fruits.greengage"), c["choices"]["fruits"].find { _1["key"] == "greengage" }["label"]
    assert_equal 90, c["choices"]["phrase_max"]
    assert c["can_edit"]

    @member.update!(visible_in_directory: false)
    assert_nil lire["qr_svg"], "pas de QR hors de l'annuaire"
  end

  test "le QR mène à la fiche de l'annuaire du portail" do
    svg = lire["qr_svg"]
    url = "http://www.example.com/my/directory/#{@member.id}"
    expected = RQRCode::QRCode.new(url).as_svg(module_size: 4, use_path: true, viewbox: true, standalone: true, color: "000")
    path = expected[/ d="([^"]+)"/, 1]
    assert_includes svg, path
  end

  test "à ton image : plante, fruit, phrase sans guillemets, verso ; un choix hors liste est refusé au champ" do
    ecrire card_plant: "foret", card_fruit: "greengage", card_phrase: "« Je plante pour demain »", card_show_stamps: false, card_show_semos: true
    assert_response :success
    assert_equal I18n.t("my_semisto.card.saved"), body["notice"]
    c = body["member_card"]
    assert_equal [ "foret", "greengage", "Je plante pour demain", false ], [ c["plant"], c["fruit"], c["phrase"], c["show_stamps"] ]

    ecrire card_plant: "cactus"
    assert_response :unprocessable_content
    assert body.dig("error", "fields", "card_plant").present?
    ecrire card_phrase: "x" * 91
    assert_response :unprocessable_content
    assert body.dig("error", "fields", "card_phrase").present?
    ecrire card_show_stamps: "oui"
    assert_response :unprocessable_content
    assert_equal "foret", @member.reload.card_plant
  end

  test "réservée aux membres de l'association ; 404 sans fiche ; un jeton sans projecto" do
    @member.member_enrollments.destroy_all
    get "/api/v1/my/card"
    assert_response :forbidden
    assert_equal "not_a_member", body.dig("error", "code")

    without = User.create!(full_name: "Noa Inconnue", email_address: "noa@exemple.org", password: "password123noa")
    @hub.memberships.create!(user: without, role: "member")
    without.update_columns(member_id: nil)
    sign_in_as without
    get "/api/v1/my/card"
    assert_response :not_found

    token = ApiToken.create!(user: @user, name: "planto-#{SecureRandom.hex(3)}", scopes: %w[planto])
    get "/api/v1/my/card", headers: { "Authorization" => "Bearer #{token.raw_token}", "X-Hub-Id" => @hub.id.to_s }
    assert_response :forbidden
    assert_equal "insufficient_scope", body.dig("error", "code")
  end

  test "en prise d'identité : la carte se lit, elle ne se change pas" do
    target = users(:two)
    target.member.member_enrollments.destroy_all
    @user.update!(superadmin: true)
    post switch_hub_path(@hub)
    post network_impersonations_path, params: { user_id: target.id, hub_id: @hub.id }
    c = lire
    assert_not c["can_edit"]
    ecrire card_fruit: "cherry"
    assert_response :forbidden
    assert_equal "impersonation_refused", body.dig("error", "code")
    assert_not_equal "cherry", target.member.reload.card_fruit
  end
end

require "test_helper"

# v2, la fiche d'une personne : GET /api/v1/people/:id/card, dans le hub de
# X-Hub-Id. Ce que ce banc gèle : ce que la fiche v1 montre (nom, rôle du hub,
# groupes du hub, heure locale, absence, ping), rien de plus ; ma fiche n'offre
# pas le ping ; une personne d'un autre hub répond 404.
class ApiPersonCardsTest < ActionDispatch::IntegrationTest
  setup do
    @me = users(:one)
    @me.update!(first_name: "Léa", last_name: "Fiche", time_format: "24h")
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @me, hub: @hub).update!(role: "admin")
    @other_one = User.create!(email_address: "camille-fiche@exemple.org", password: "secret123!",
                          first_name: "Camille", last_name: "Fichier", timezone: "Brussels",
                          away_from: Date.current - 1, away_until: Date.current + 6, away_message: "En formation")
    Membership.find_or_create_by!(user: @other_one, hub: @hub)
    sign_in_as @me
  end

  def carte(user, hub: @hub)
    get "/api/v1/people/#{user.id}/card", headers: { "X-Hub-Id" => hub.id.to_s }
    JSON.parse(response.body)["person_card"]
  end

  test "la fiche d'une autre personne : nom, rôle, groupes du hub, heure locale, absence, ping" do
    group = Group.create!(hub: @hub, name: "Pépinière")
    group.users << @other_one
    c = carte(@other_one)
    assert_response :success
    assert_equal "Camille Fichier", c["name"]
    assert_equal "Camille", c["display_name"]
    assert_equal false, c["me"]
    assert_equal "Membre", c["role"]
    assert_equal [ "Pépinière" ], c["groups"]
    assert_match(/heure locale/, c["local_time"])
    assert_equal true, c.dig("away", "current")
    assert_equal "Absent·e", c.dig("away", "title")
    assert_equal "En formation", c.dig("away", "message")
    assert_equal true, c["pingable"]
    assert_nil c["avatar_url"]
  end

  test "l'avatar envoyé voyage, comme dans la fiche v1" do
    @other_one.avatar.attach(io: File.open(Rails.root.join("test/fixtures/files/avatar.png")), filename: "avatar.png", content_type: "image/png")
    assert_match %r{\A/rails/active_storage/}, carte(@other_one)["avatar_url"]
  end

  test "ma fiche : admin, pas de ping, pas d'heure locale sans fuseau, pas d'absence" do
    @me.update!(timezone: nil, away_from: nil, away_until: nil)
    c = carte(@me)
    assert_equal true, c["me"]
    assert_equal "Admin", c["role"]
    assert_equal false, c["pingable"]
    assert_nil c["local_time"]
    assert_nil c["away"]
  end

  test "une absence passée ne se montre plus ; une absence à venir est « prévue »" do
    @other_one.update!(away_from: Date.current - 10, away_until: Date.current - 2)
    assert_nil carte(@other_one)["away"]
    @other_one.update!(away_from: Date.current + 3, away_until: Date.current + 5, away_message: nil)
    a = carte(@other_one)["away"]
    assert_equal false, a["current"]
    assert_match(/Absence prévue du/, a["title"])
    assert_nil a["dates"]
    assert_nil a["message"]
  end

  test "une personne d'un autre hub n'a pas de fiche ici : 404" do
    foreign = User.create!(email_address: "ailleurs-fiche@exemple.org", password: "secret123!", first_name: "Ailleurs")
    Membership.create!(user: foreign, hub: hubs(:catalunya))
    get "/api/v1/people/#{foreign.id}/card", headers: { "X-Hub-Id" => @hub.id.to_s }
    assert_response :not_found
  end
end

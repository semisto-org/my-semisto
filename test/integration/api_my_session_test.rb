require "test_helper"

# v2, « Me déconnecter » de l'en-tête de « Mon profil » (DELETE /api/v1/my/session),
# jumeau de la v1 DELETE /my/logout. Ce que ce banc gèle :
# - la session de l'app de ce navigateur se ferme, l'écran est renvoyé à la
#   connexion du portail ;
# - un jeton Bearer ne déconnecte personne (403 screen_only) ;
# - une écriture portée par la session exige la même origine.
# Personnes fictives.
class ApiMySessionTest < ActionDispatch::IntegrationTest
  MEME_ORIGINE = { "Origin" => "http://www.example.com" }.freeze

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
  end

  def body = JSON.parse(response.body)

  test "se déconnecter ferme la session de l'app et renvoie à la connexion du portail" do
    sign_in_as @user
    session = Current.session
    delete "/api/v1/my/session", headers: MEME_ORIGINE, as: :json
    assert_response :success
    assert_equal "/session/new", body["redirect"]
    assert_not Session.exists?(session.id), "la session de l'app est fermée"
    get "/api/v1/my/profile"
    assert_response :unauthorized
  end

  test "une autre origine ne déconnecte pas ; un jeton non plus" do
    sign_in_as @user
    delete "/api/v1/my/session", as: :json
    assert_response :forbidden
    assert_equal "cross_origin", body.dig("error", "code")
    assert Session.exists?(Current.session.id)

    reset!
    jeton = ApiToken.create!(user: @user, name: "projecto-#{SecureRandom.hex(3)}", scopes: %w[projecto])
    delete "/api/v1/my/session", headers: { "Authorization" => "Bearer #{jeton.raw_token}", "X-Hub-Id" => @hub.id.to_s }, as: :json
    assert_response :forbidden
    assert_equal "screen_only", body.dig("error", "code")
  end
end

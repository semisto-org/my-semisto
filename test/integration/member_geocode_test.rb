require "test_helper"

# 2026-11-04 (Michael) — la position d'un membre sur la carte de l'annuaire se
# calcule toute seule depuis sa ville, à l'enregistrement de Mon Profil, et la
# passe de nuit rattrape les membres qui ont une ville sans position.
class MemberGeocodeTest < ActionDispatch::IntegrationTest
  class FakeTransport
    attr_reader :queries

    def initialize(answers) = (@answers = answers; @queries = [])

    def get_json(params)
      @queries << params[:q]
      hit = @answers[params[:q]]
      hit ? [ { "lat" => hit[0].to_s, "lon" => hit[1].to_s } ] : []
    end
  end

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @member.update_columns(city: "", latitude: nil, longitude: nil)
    @transport = FakeTransport.new("Namur" => [ 50.4674, 4.872 ], "Yvoir" => [ 50.3279, 4.8794 ])
    CityGeocoder.transport = @transport
  end

  teardown do
    CityGeocoder.transport = nil
    MySemisto::AuthThrottle.reset!
  end

  def sign_in_portal
    get "/my/auth/verify", params: { token: MySemisto::Token.login_link(@member) }
  end

  test "saving a city without coordinates geocodes it" do
    sign_in_portal
    patch "/my/profile", params: { member: { city: "Namur", latitude: "", longitude: "" } }
    assert_redirected_to "/my/profile"
    @member.reload
    assert_in_delta 50.4674, @member.latitude.to_f, 0.0001
    assert_in_delta 4.872, @member.longitude.to_f, 0.0001
  end

  test "changing the city replaces the old position even if stale coordinates are posted" do
    @member.update_columns(city: "Namur", latitude: 50.4674, longitude: 4.872)
    sign_in_portal
    patch "/my/profile", params: { member: { city: "Yvoir" } }
    @member.reload
    assert_in_delta 50.3279, @member.latitude.to_f, 0.0001
  end

  test "an unknown city saves the profile without a position" do
    sign_in_portal
    patch "/my/profile", params: { member: { city: "Nulle-part-sur-Meuse" } }
    assert_redirected_to "/my/profile"
    assert_equal "Nulle-part-sur-Meuse", @member.reload.city
    assert_nil @member.latitude
  end

  test "a geocoder failure never blocks the save" do
    CityGeocoder.transport = Object.new.tap { |t| def t.get_json(_) = raise(SocketError, "offline") }
    sign_in_portal
    patch "/my/profile", params: { member: { city: "Namur" } }
    assert_redirected_to "/my/profile"
    assert_nil @member.reload.latitude
  end

  test "the profile form has no geolocate button any more" do
    sign_in_portal
    get "/my/profile"
    assert_select "[data-my-semisto-geocode-target=button]", count: 0
    assert_select "p", text: I18n.t("my_semisto.profile.geocode.hint")
  end

  test "the nightly pass geocodes members with a city and no position" do
    @member.update_columns(city: "Yvoir")
    other = members(:two_member)
    other.update_columns(city: "Namur", latitude: 1, longitude: 1)

    MemberGeocodeJob.perform_now(pause: 0)

    assert_in_delta 50.3279, @member.reload.latitude.to_f, 0.0001
    assert_in_delta 1, other.reload.latitude.to_f, 0.0001
    assert_not_includes @transport.queries, "Namur"
  end
end

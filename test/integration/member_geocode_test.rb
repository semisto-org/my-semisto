require "test_helper"

# 2026-11-04 (Michael) — la position d'un membre sur la carte de l'annuaire se
# calcule toute seule depuis sa ville, à l'enregistrement de Mon Profil, et la
# passe de nuit rattrape les membres qui ont une ville sans position.
class MemberGeocodeTest < ActionDispatch::IntegrationTest
  include ActiveJob::TestHelper

  # `answers` : la recherche libre d'un membre (son profil) ; `settlements` : la
  # recherche d'une COMMUNE (`addressdetails=1`), avec le type de lieu que
  # Nominatim donnerait. Parmi les lieux habités (`featureType=settlement`),
  # seuls ceux-là sortent, comme chez Nominatim.
  class FakeTransport
    INHABITED_PLACES = %w[city town village municipality hamlet].freeze
    attr_reader :queries, :settlement_queries

    def initialize(answers, settlements = {}) = (@answers = answers; @settlements = settlements; @queries = []; @settlement_queries = [])

    def get_json(params)
      if params[:addressdetails]
        @settlement_queries << params[:q]
        lat, lng, type, address = @settlements[params[:q]]
        return [] if lat.nil? || (params[:featureType] && !INHABITED_PLACES.include?(type))
        return [ { "lat" => lat.to_s, "lon" => lng.to_s, "addresstype" => type, "address" => address || {} } ]
      end
      @queries << params[:q]
      hit = @answers[params[:q]]
      hit ? [ { "lat" => hit[0].to_s, "lon" => hit[1].to_s } ] : []
    end
  end

  setup do
    MySemisto::AuthThrottle.reset!
    @member = members(:one_member)
    @member.update_columns(city: "", latitude: nil, longitude: nil)
    @transport = FakeTransport.new(
      { "Namur" => [ 50.4674, 4.872 ], "Yvoir" => [ 50.3279, 4.8794 ], "Rue du Bois 12, Gembloux" => [ 50.611111, 4.722222 ],
        "Rue des Tilleuls 4 Namur" => [ 50.466912, 4.867531 ] },
      { "namur" => [ 50.4628, 4.8682, "city" ], "yvoir" => [ 50.3214, 4.8789, "village" ], "gembloux" => [ 50.5614, 4.6983, "town" ],
        # Une adresse saisie comme commune : Nominatim rendrait une rue, refusée.
        "rue des tilleuls 4 namur" => [ 50.466912, 4.867531, "road" ] }
    )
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
    get "/my/profile", params: { ancienne: 1 }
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

  test "the profile save enqueues the commune pass only when the city moves to an unknown commune" do
    sign_in_portal
    assert_enqueued_with(job: MunicipalityGeocodeJob) do
      patch "/my/profile", params: { member: { city: "Rue du Bois 12, Gembloux" } }
    end
    assert_equal [ "Rue du Bois 12, Gembloux" ], @transport.queries, "le profil ne fait qu'une requête : la sienne"
    assert_empty @transport.settlement_queries
    assert_in_delta 50.611111, @member.reload.latitude.to_f, 0.0001, "le profil garde sa position précise"

    perform_enqueued_jobs(only: MunicipalityGeocodeJob)
    municipality = CommunePosition.find_by(key: "gembloux")
    assert_equal "Gembloux", municipality.name
    assert_in_delta 50.5614, municipality.latitude.to_f, 0.0001
    assert_equal [ "gembloux" ], @transport.settlement_queries.uniq, "la requête est la clé normalisée, pas l'orthographe saisie"

    assert_no_enqueued_jobs(only: MunicipalityGeocodeJob) do
      patch "/my/profile", params: { member: { city: "Rue du Bois 14, GEMBLOUX" } } # commune connue
      patch "/my/profile", params: { member: { city: "Rue du Bois 14, GEMBLOUX", bio: "Bonjour" } } # ville inchangée
    end
  end

  test "a city typed as an address gives the commune no point, so the member no pin" do
    @member.update_columns(city: "Rue des Tilleuls 4 Namur", latitude: 50.466912, longitude: 4.867531)
    MunicipalityGeocodeJob.perform_now(pause: 0)
    row = CommunePosition.find_by(key: "rue des tilleuls 4 namur")
    assert_nil row.latitude, "un résultat qui n'est pas un lieu habité est refusé"
    assert_nil MemberDirectory.position_of(@member)
    assert_nil MemberDirectory.municipality_positions[@member.id]
  end

  test "the nightly pass geocodes communes not yet known, retries those not found and refreshes stale ones" do
    @member.update_columns(city: "Les 4 Sources, Yvoir", latitude: 1, longitude: 1)
    members(:two_member).update_columns(city: "Namur", latitude: 1, longitude: 1)
    CommunePosition.create!(key: "namur", name: "namur", geocoded_at: 1.day.ago) # pas trouvée hier
    CommunePosition.create!(key: "gembloux", name: "Gembloux", latitude: 1, longitude: 1, geocoded_at: 1.year.ago)
    Member.create!(name: "Gaby Fictive", email: "gaby-fictive@exemple.org", city: "Gembloux", latitude: 1, longitude: 1)

    MemberGeocodeJob.perform_now(pause: 0)

    assert_in_delta 50.3214, CommunePosition.find_by(key: "yvoir").latitude.to_f, 0.0001
    assert_in_delta 50.4628, CommunePosition.find_by(key: "namur").latitude.to_f, 0.0001
    assert_in_delta 50.5614, CommunePosition.find_by(key: "gembloux").latitude.to_f, 0.0001, "un point ancien est rafraîchi"
    assert_not_includes @transport.settlement_queries, "Les 4 Sources, Yvoir"

    @transport.settlement_queries.clear
    MemberGeocodeJob.perform_now(pause: 0)
    assert_empty @transport.settlement_queries, "un point frais n'est pas regéocodé"
  end
end

require "test_helper"
require Rails.root.join("db/migrate/20261204071343_enqueue_commune_geocode")

# 2026-12 — le point d'une commune de la carte de l'annuaire : sa commune se lit
# dans la ville sans prendre un pays ni un code postal pour elle, elle se géocode
# comme lieu habité dans les pays de l'association, et le déploiement enfile la
# première passe sans appel réseau.
class MunicipalityPositionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "la commune saute un pays ou un code postal final, et le code postal collé devant" do
    {
      "Namur, Belgique" => "Namur",
      "Rue des Tilleuls 4, 5000 Namur, Belgium" => "Namur",
      "Namur, 5000" => "Namur",
      "Namur 5000" => "Namur",
      "Rue des Tilleuls 4, Namur B-5000" => "Namur",
      "5000 Namur" => "Namur",
      "Les 4 Sources, Yvoir" => "Yvoir",
      "Luxembourg" => "Luxembourg",
      "L-1234 Luxembourg, Luxembourg" => "Luxembourg",
      "Lille, France" => "Lille"
    }.each do |city, municipality|
      assert_equal municipality, CommunePosition.municipality_of(city), city.inspect
    end
    assert_nil CommunePosition.municipality_of("")
    assert_equal CommunePosition.key_for_city("Namur"), CommunePosition.key_for_city("namur, Belgique")
  end

  test "la recherche d'une commune vise les lieux habités des pays de l'association" do
    transport = Object.new
    def transport.params = @params
    def transport.get_json(params) = (@params = params; [ { "lat" => "50.4628", "lon" => "4.8682", "addresstype" => "city" } ])
    CityGeocoder.transport = transport
    assert_equal [ BigDecimal("50.4628"), BigDecimal("4.8682") ], CityGeocoder.settlement("namur")
    assert_equal "settlement", transport.params[:featureType]
    assert_equal "be,fr,lu,nl,de,ch", transport.params[:countrycodes]
  ensure
    CityGeocoder.transport = nil
  end

  # Un faux Nominatim : `locations` donne, par requête, [lat, lng, type, adresse].
  # Parmi les lieux habités (`featureType=settlement`), seuls ceux-là sortent.
  def fake_nominatim(venues)
    queries = []
    transport = Object.new
    transport.define_singleton_method(:queries) { queries }
    transport.define_singleton_method(:get_json) do |params|
      queries << [ params[:q], params[:featureType] ]
      lat, lng, type, address = venues[params[:q]]
      next [] if lat.nil? || (params[:featureType] && !%w[city town village municipality hamlet].include?(type))
      [ { "lat" => lat.to_s, "lon" => lng.to_s, "addresstype" => type, "address" => address || {} } ]
    end
    CityGeocoder.transport = transport
  end

  test "un quartier est une commune : Louvain-la-Neuve (city_district) et un faubourg (suburb) ont un point" do
    fake_nominatim("louvain-la-neuve" => [ 50.6681, 4.6118, "city_district" ], "salzinnes" => [ 50.4597, 4.8431, "suburb" ])
    assert_equal [ BigDecimal("50.6681"), BigDecimal("4.6118") ], CityGeocoder.settlement("louvain-la-neuve")
    assert_equal [ BigDecimal("50.4597"), BigDecimal("4.8431") ], CityGeocoder.settlement("salzinnes")
  ensure
    CityGeocoder.transport = nil
  end

  test "une rue ou une maison ne donne jamais son propre point : celui de sa commune, sinon rien" do
    fake_nominatim(
      "rue des tilleuls 4 namur" => [ 50.466912, 4.867531, "road", { "road" => "Rue des Tilleuls", "city" => "Namur" } ],
      "namur" => [ 50.4628, 4.8682, "city" ],
      "chemin perdu 9" => [ 50.611111, 5.522222, "house", { "road" => "Chemin perdu" } ]
    )
    assert_equal [ BigDecimal("50.4628"), BigDecimal("4.8682") ], CityGeocoder.settlement("rue des tilleuls 4 namur"), "le point de Namur, pas celui de la maison"
    assert_nil CityGeocoder.settlement("chemin perdu 9"), "une maison sans commune connue : pas de point"
  ensure
    CityGeocoder.transport = nil
  end

  test "une passe ne demande chaque commune qu'une fois, même introuvable, quel que soit le nombre de membres" do
    queries = []
    transport = Object.new
    transport.define_singleton_method(:get_json) { |params| queries << params[:q] if params[:featureType]; [] }
    CityGeocoder.transport = transport
    [ "Namur", "namur", "Rue X 1, Namur", "Namur, Belgique", "Yvoir" ].each_with_index do |city, i|
      Member.create!(name: "Membre #{i}", email: "membre-#{i}@exemple.org", city: city)
    end
    CommunePosition.geocode_pending!
    # Une passe par clé : une seule recherche parmi les lieux habités (la recherche libre qui suit ne se compte pas).
    assert_equal 1, queries.count("namur")
    assert_equal 1, queries.count("yvoir")
  ensure
    CityGeocoder.transport = nil
  end

  test "la migration de déploiement enfile la passe des communes en production seulement, sans appel réseau" do
    CityGeocoder.transport = Object.new.tap { |t| def t.get_json(_) = raise("appel réseau pendant la migration") }
    migrate = -> { ActiveRecord::Migration.suppress_messages { EnqueueCommuneGeocode.new.migrate(:up) } }
    assert_no_enqueued_jobs(only: MunicipalityGeocodeJob, &migrate)
    stub_singleton(Rails, :env, -> { ActiveSupport::EnvironmentInquirer.new("production") }) do
      assert_enqueued_with(job: MunicipalityGeocodeJob, &migrate)
    end
  ensure
    CityGeocoder.transport = nil
  end
end

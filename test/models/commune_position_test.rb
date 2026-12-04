require "test_helper"
require Rails.root.join("db/migrate/20261204071343_enqueue_commune_geocode")

# 2026-12 — le point d'une commune de la carte de l'annuaire : sa commune se lit
# dans la ville sans prendre un pays ni un code postal pour elle, elle se géocode
# comme lieu habité dans les pays de l'association, et le déploiement enfile la
# première passe sans appel réseau.
class CommunePositionTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  test "la commune saute un pays ou un code postal final, et le code postal collé devant" do
    {
      "Namur, Belgique" => "Namur",
      "Rue des Tilleuls 4, 5000 Namur, Belgium" => "Namur",
      "Namur, 5000" => "Namur",
      "5000 Namur" => "Namur",
      "Les 4 Sources, Yvoir" => "Yvoir",
      "Luxembourg" => "Luxembourg",
      "L-1234 Luxembourg, Luxembourg" => "Luxembourg",
      "Lille, France" => "Lille"
    }.each do |ville, commune|
      assert_equal commune, CommunePosition.commune_of(ville), ville.inspect
    end
    assert_nil CommunePosition.commune_of("")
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

  test "une passe ne demande chaque commune qu'une fois, même introuvable, quel que soit le nombre de membres" do
    queries = []
    transport = Object.new
    transport.define_singleton_method(:get_json) { |params| queries << params[:q]; [] }
    CityGeocoder.transport = transport
    [ "Namur", "namur", "Rue X 1, Namur", "Namur, Belgique", "Yvoir" ].each_with_index do |ville, i|
      Member.create!(name: "Membre #{i}", email: "membre-#{i}@exemple.org", city: ville)
    end
    CommunePosition.geocode_pending!
    assert_equal 1, queries.count("namur")
    assert_equal 1, queries.count("yvoir")
  ensure
    CityGeocoder.transport = nil
  end

  test "la migration de déploiement enfile la passe des communes, sans appel réseau" do
    CityGeocoder.transport = Object.new.tap { |t| def t.get_json(_) = raise("appel réseau pendant la migration") }
    assert_enqueued_with(job: CommuneGeocodeJob) do
      ActiveRecord::Migration.suppress_messages { EnqueueCommuneGeocode.new.migrate(:up) }
    end
  ensure
    CityGeocoder.transport = nil
  end
end

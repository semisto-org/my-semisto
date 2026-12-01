require "test_helper"

# La lecture d'une carte du Semisto Designer, SANS jamais appeler le Designer :
# le transport est remplacé par un double qui rend ce que le vrai serveur MCP
# rend (relevé sur `get_map` / `list_features` le 2026-10-07).
class SemistoDesignerTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  # Un faux transport : il répond par outil, et retient ce qu'on lui a demandé.
  class FauxTransport
    attr_reader :appels

    def initialize(reponses)
      @reponses = reponses
      @appels = []
    end

    def call_tool(name, arguments)
      @appels << [ name, arguments ]
      reponse = @reponses.fetch(name)
      reponse.is_a?(Proc) ? reponse.call(arguments) : reponse
    end
  end

  test "l'URL d'une carte donne son numéro, une autre adresse ne donne rien" do
    assert_equal 14, SemistoDesigner.map_id_from("https://designer.semisto.org/maps/14")
    assert_equal 14, SemistoDesigner.map_id_from("https://designer.semisto.org/maps/14/plants")
    assert_nil SemistoDesigner.map_id_from("https://designer.semisto.org/maps")
    assert_nil SemistoDesigner.map_id_from("https://example.org/maps/14")
    assert_nil SemistoDesigner.map_id_from("pas une url du tout")
    assert_nil SemistoDesigner.map_id_from(nil)
  end

  test "la carte garde ce que la tuile peint, et rien de plus" do
    transport = FauxTransport.new(
      "get_map" => {
        "id" => 14, "name" => "Flaya", "url" => "https://designer.semisto.org/maps/14",
        "stage" => "design", "area_m2" => 1893.6, "updated_at" => "2026-10-06T23:05:13+02:00",
        "boundary" => { "type" => "Polygon", "coordinates" => [ [ [ 4.9787, 50.3429 ], [ 4.9782, 50.3428 ], [ 4.9782, 50.3434 ] ] ] },
        "palette" => [ { "species_id" => 3, "strata" => "canopy" }, { "species_id" => 54, "strata" => "shrub" } ],
        "elements" => { "by_layer" => { "plants" => { "active" => 169 } } },
        # Ce qu'on NE garde PAS : la fiche projet, les limites, les permissions.
        "project" => { "ambitions" => { "notes" => "un éden verdoyant" } },
        # L'offre (étape 7) : son adresse, et le budget de la version acceptée.
        "offer" => { "url" => "https://terranova.semisto.org/maps/14/offer",
                     "versions" => [ { "number" => 1, "status" => "sent" }, { "number" => 2, "status" => "accepted" } ],
                     "accepted" => { "number" => 2, "label" => "V2", "total_htva" => 8264.46, "hours_max" => 52,
                                     "phases" => [ { "key" => "design" } ] } }
      },
      "list_features" => lambda { |args|
        next { "features" => [], "next_after_id" => nil } if args[:layer] == "water"

        { "features" => [
          { "geometry" => { "type" => "Point", "coordinates" => [ 4.9784, 50.3431 ] }, "properties" => { "species_id" => 3 } },
          { "geometry" => { "type" => "Point", "coordinates" => [ 4.9785, 50.3432 ] }, "properties" => { "species_id" => 54 } }
        ], "next_after_id" => nil }
      }
    )

    carte = SemistoDesigner::Card.fetch(14, transport: transport)

    assert_equal "Flaya", carte["name"]
    assert_equal "design", carte["stage"]
    assert_equal 169, carte["placed"]
    assert_equal({ "canopy" => 1, "shrub" => 1 }, carte["palette"])
    assert_equal 1, carte["boundary"].size
    assert_equal [ [ 4.9784, 50.3431, "canopy" ], [ 4.9785, 50.3432, "shrub" ] ], carte["plants"]
    assert_nil carte["project"], "la fiche projet n'a rien à faire dans une tuile"
    assert_equal 2, carte.dig("offer", "versions")
    assert_equal({ "number" => 2, "label" => "V2", "total_htva" => 8264.46, "hours_max" => 52 }, carte.dig("offer", "accepted"))
  end

  test "une étape inconnue ne se recopie pas telle quelle" do
    transport = FauxTransport.new(
      "get_map" => { "id" => 1, "name" => "X", "stage" => "n'importe quoi", "palette" => [] },
      "list_features" => { "features" => [], "next_after_id" => nil }
    )

    assert_nil SemistoDesigner::Card.fetch(1, transport: transport)["stage"]
  end

  test "le job garde la lecture sur l'outil, et encaisse une panne du Designer" do
    hub = hubs(:wallonie)
    user = users(:one)
    projet = Project.create!(hub: hub, name: "Flaya", kind: "design", creator: user)
    outil = projet.install_tool!(kind: "designer_map", creator: user, url: "https://designer.semisto.org/maps/14")

    transport = FauxTransport.new(
      "get_map" => { "id" => 14, "name" => "Flaya", "stage" => "observe", "area_m2" => 1000, "palette" => [] },
      "list_features" => { "features" => [], "next_after_id" => nil }
    )

    ENV["SEMISTO_DESIGNER_TOKEN"] = "sdp_faux"
    DesignerMapRefreshJob.new.perform(outil, transport: transport)
    assert_equal "Flaya", outil.reload.designer_card["name"]
    assert_not outil.designer_card_stale?

    # Designer en panne : la lecture d'avant reste, le job ne lève pas.
    en_panne = Object.new
    def en_panne.call_tool(*) = raise(SemistoDesigner::Error, "Designer injoignable")
    DesignerMapRefreshJob.new.perform(outil, transport: en_panne)
    assert_equal "Flaya", outil.reload.designer_card["name"]
  ensure
    ENV.delete("SEMISTO_DESIGNER_TOKEN")
  end

  test "sans jeton, rien n'est demandé au Designer" do
    hub = hubs(:wallonie)
    user = users(:one)
    projet = Project.create!(hub: hub, name: "Flaya", kind: "design", creator: user)
    outil = projet.install_tool!(kind: "designer_map", creator: user, url: "https://designer.semisto.org/maps/14")

    assert_no_enqueued_jobs(only: DesignerMapRefreshJob) { outil.refresh_designer_card_later }
    assert_nil outil.reload.designer_card
  end
end

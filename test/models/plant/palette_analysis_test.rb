require "test_helper"

# Ce qu'une palette dit d'elle-même. Les trois lectures qui font la différence
# entre une liste de noms et une conception : le calendrier et ses creux, les
# fonctions couvertes et celles qui manquent, l'emprise au sol.
class Plant::PaletteAnalysisTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @member = Member.create!(email: "conceptrice@example.com", name: "Alice Vermeulen", locale: "fr")
    @member.member_enrollments.create!(hub: @hub)
    @palette = @member.plant_palettes.create!(name: "Jardin-forêt du Bois Joli")

    @amelanchier = Plant::Species.create!(latin_name: "Amelanchier alnifolia", plant_type: "shrub",
                                          height_max_cm: 500, spread_max_cm: 400,
                                          harvest_months: %w[jun jul], eco_services_provided: %w[mellifere])
    @elaeagnus = Plant::Species.create!(latin_name: "Elaeagnus umbellata", plant_type: "shrub",
                                        height_max_cm: 500, spread_max_cm: 500, is_invasive: true,
                                        harvest_months: %w[sep oct nov],
                                        eco_services_provided: %w[nitrogen mellifere windbreak organic-matter])
  end

  test "le calendrier nomme ses creux" do
    @palette.add_species(@amelanchier, added_by: @member)
    @palette.add_species(@elaeagnus, added_by: @member)
    analysis = @palette.analysis

    assert_equal %w[Amelanchier\ alnifolia], analysis.harvest_calendar["jun"].map(&:latin_name)
    assert_equal 2, analysis.harvest_calendar["jul"].size + analysis.harvest_calendar["sep"].size
    # Rien de décembre à mai : c'est là que la conversation de conception commence.
    assert_includes analysis.harvest_gaps, "dec"
    assert_includes analysis.harvest_gaps, "feb"
    assert_not_includes analysis.harvest_gaps, "sep"
    assert_equal 5, analysis.harvest_months_covered
  end

  test "les fonctions couvertes et surtout celles qui manquent" do
    @palette.add_species(@elaeagnus, added_by: @member)
    analysis = @palette.analysis

    assert_includes analysis.covered_functions, "nitrogen"
    assert_includes analysis.covered_functions, "windbreak"
    assert_includes analysis.missing_functions, "ground-cover"
    assert_includes analysis.missing_functions, "minerals"
    assert_equal [ @elaeagnus ], analysis.functions["nitrogen"]
  end

  test "l'emprise au sol compte les quantités et met à part ce qu'elle ignore" do
    @palette.add_species(@amelanchier, added_by: @member).update!(quantity: 2)
    without_footprint = Plant::Species.create!(latin_name: "Rubus phoenicolasius")
    @palette.add_species(without_footprint, added_by: @member)
    analysis = @palette.analysis

    # Deux couronnes de 4 m de diamètre : 2 × π × 2² ≈ 25,1 m².
    assert_in_delta 25.1, analysis.footprint_m2, 0.1
    assert_equal [ without_footprint ], analysis.species_without_spread
    assert_equal 3, analysis.plant_count
  end

  test "une autostérile seule est signalée, deux cultivars la sauvent" do
    apple_tree = Plant::Species.create!(latin_name: "Malus domestica", fertility: "self-sterile", height_max_cm: 600)
    boskoop = Plant::Variety.create!(species: apple_tree, latin_name: "Belle de Boskoop")
    reinette = Plant::Variety.create!(species: apple_tree, latin_name: "Reine des Reinettes")

    @palette.add_variety(boskoop, added_by: @member)
    assert_equal [ :self_sterile ], @palette.analysis.pollination_alerts.map { |a| a[:kind] }

    @palette.add_variety(reinette, added_by: @member)
    assert_empty @palette.reload.analysis.pollination_alerts
  end

  test "trois exemplaires du même cultivar restent des clones" do
    apple_tree = Plant::Species.create!(latin_name: "Malus domestica", fertility: "self-sterile", height_max_cm: 600)
    boskoop = Plant::Variety.create!(species: apple_tree, latin_name: "Belle de Boskoop")
    @palette.add_variety(boskoop, added_by: @member).update!(quantity: 3)

    assert_equal [ :self_sterile ], @palette.analysis.pollination_alerts.map { |a| a[:kind] },
                 "trois greffes du même cultivar ne se pollinisent pas entre elles"
  end

  test "des semis d'espèce nue se pollinisent entre eux" do
    argousier = Plant::Species.create!(latin_name: "Hippophae rhamnoides", fertility: "dioecious", height_max_cm: 400)
    @palette.add_species(argousier, added_by: @member).update!(quantity: 2)

    assert_empty @palette.analysis.pollination_alerts
  end

  test "un pied dioïque seul est signalé" do
    argousier = Plant::Species.create!(latin_name: "Hippophae rhamnoides", fertility: "dioecious", height_max_cm: 400)
    @palette.add_species(argousier, added_by: @member)

    assert_equal [ :dioecious ], @palette.analysis.pollination_alerts.map { |a| a[:kind] }
  end

  test "l'espèce nue et ses cultivars cohabitent dans la même palette" do
    apple_tree = Plant::Species.create!(latin_name: "Malus domestica", height_max_cm: 600)
    boskoop = Plant::Variety.create!(species: apple_tree, latin_name: "Belle de Boskoop")

    @palette.add_species(apple_tree, added_by: @member)
    @palette.add_variety(boskoop, added_by: @member)
    # Mais deux fois le même cultivar ne fait qu'une ligne.
    @palette.add_variety(boskoop, added_by: @member)

    assert_equal 2, @palette.entries.count
    assert_equal [ "Belle de Boskoop", "Malus domestica" ], @palette.entries.map(&:display_name).sort
  end

  test "un cultivar d'une autre espèce est refusé" do
    apple_tree = Plant::Species.create!(latin_name: "Malus domestica")
    pear_tree = Plant::Species.create!(latin_name: "Pyrus communis")
    conference = Plant::Variety.create!(species: pear_tree, latin_name: "Conférence")

    entry = @palette.entries.build(species: apple_tree, variety: conference)
    assert_not entry.valid?
    assert_includes entry.errors.attribute_names, :variety
  end
end

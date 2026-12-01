require "test_helper"

# Ce que le catalogue SAIT, par opposition à ce que le schéma AFFIRME.
#
# Le cas fondateur est réel : *Lonicera implexa*, liane méditerranéenne
# persistante, s'affichait « Arbre / Caduc / Frais / Autofertile » — quatre
# affirmations, trois fausses, toutes issues des défauts de colonnes sur une
# fiche que personne n'avait jamais ouverte. 428 fiches sur 1113 étaient dans ce
# cas.
class Plant::KnowledgeTest < ActiveSupport::TestCase
  setup { Rails.cache.clear }

  test "une fiche jamais renseignée n'affirme aucun de ses défauts" do
    coquille = Plant::Species.create!(latin_name: "Lonicera implexa", common_names_fr: "Chèvrefeuille des Baléares")

    %w[plant_type soil_moisture fertility foliage_type life_cycle root_system growth_rate soil_richness].each do |field|
      assert_not Plant::Knowledge.known?(coquille, field),
                 "#{field} porte le défaut du schéma sur une fiche vide : il ne doit rien affirmer"
    end

    completeness = Plant::Knowledge.completeness(coquille)
    assert_equal 0, completeness.known
    assert_equal :undocumented, completeness.level
  end

  test "la même valeur devient un constat dès que la fiche porte une mesure" do
    # Une hauteur ne s'invente pas : elle prouve que quelqu'un a renseigné la fiche.
    mesuree = Plant::Species.create!(latin_name: "Corylus avellana", height_max_cm: 600)

    assert Plant::Knowledge.known?(mesuree, "soil_moisture")
    assert Plant::Knowledge.known?(mesuree, "height")
    assert_not Plant::Knowledge.known?(mesuree, "spread"), "l'emprise reste inconnue tant qu'elle n'est pas mesurée"
  end

  test "une fiche auditée est crue sur parole" do
    auditee = Plant::Species.create!(latin_name: "Malus sylvestris", audited_at: Time.current, audited_by: "Nova")

    assert Plant::Knowledge.known?(auditee, "fertility")
    assert Plant::Knowledge.known?(auditee, "plant_type")
  end

  test "une valeur hors défaut est toujours un constat" do
    sec = Plant::Species.create!(latin_name: "Rosmarinus officinalis", soil_moisture: "dry")

    assert Plant::Knowledge.known?(sec, "soil_moisture")
    assert_not Plant::Knowledge.known?(sec, "foliage_type"), "le feuillage, lui, porte encore son défaut"
  end

  test "une liste vide ne sait rien, une liste remplie sait" do
    muette = Plant::Species.create!(latin_name: "Rubus phoenicolasius")
    parlante = Plant::Species.create!(latin_name: "Rubus idaeus", exposures: %w[sun], harvest_months: %w[jul aug])

    assert_not Plant::Knowledge.known?(muette, "exposures")
    assert_not Plant::Knowledge.known?(muette, "harvest_months")
    assert Plant::Knowledge.known?(parlante, "exposures")
    assert Plant::Knowledge.known?(parlante, "harvest_months")
  end

  test "la complétude se mesure sur les douze critères de conception" do
    riche = Plant::Species.create!(
      latin_name: "Elaeagnus umbellata", plant_type: "shrub", height_max_cm: 500, spread_max_cm: 500,
      hardiness: "zone-5", exposures: %w[sun], soil_moisture: "dry", edible_parts: %w[fruit],
      harvest_months: %w[sep oct], foliage_type: "deciduous", life_cycle: "perennial",
      fertility: "self-sterile", eco_services_provided: %w[nitrogen], audited_at: Time.current
    )

    completeness = Plant::Knowledge.completeness(riche)
    assert_equal 12, completeness.known
    assert_equal 100, completeness.percent
    assert_equal :documented, completeness.level
    assert completeness.documented?
  end

  test "chaque critère sait combien de fiches il ne peut pas atteindre" do
    Plant::Species.create!(latin_name: "Lonicera implexa")
    Plant::Species.create!(latin_name: "Lonicera caprifolium")
    Plant::Species.create!(latin_name: "Lonicera periclymenum", exposures: %w[shade], height_max_cm: 400)

    assert_equal 2, Plant::Knowledge.unknown_count(:exposures)
    assert_equal 2, Plant::Knowledge.unknown_count(:height)
    # `soil_moisture` porte son défaut partout : seules les deux coquilles l'ignorent.
    assert_equal 2, Plant::Knowledge.unknown_count(:soil_moisture)
  end

  test "la valeur estampillée en masse par un import ne vaut pas un constat" do
    # 30 coquilles toutes « tree » : sur la population jamais renseignée, cette
    # valeur n'est plus une strate constatée mais la trace d'un import.
    30.times { |i| Plant::Species.create!(latin_name: "Coquille numero #{i}", plant_type: "tree") }
    exception = Plant::Species.create!(latin_name: "Hedera helix", plant_type: "climber")

    assert_equal "tree", Plant::Knowledge.filler_value("plant_type")
    assert_not Plant::Knowledge.known?(Plant::Species.find_by(latin_name: "Coquille numero 1"), "plant_type")
    # Celle qui dit autre chose que la masse dit quelque chose.
    assert Plant::Knowledge.known?(exception, "plant_type")
  end

  test "aucune inférence de remplissage sur un catalogue trop petit" do
    3.times { |i| Plant::Species.create!(latin_name: "Petite fiche #{i}", plant_type: "tree") }

    assert_nil Plant::Knowledge.filler_value("plant_type")
    assert Plant::Knowledge.known?(Plant::Species.find_by(latin_name: "Petite fiche 1"), "plant_type"),
           "sans population de référence, on ne présume pas l'ignorance"
  end

  test "le scope documenté et la règle fiche à fiche disent la même chose" do
    Plant::Species.create!(latin_name: "Lonicera implexa")
    Plant::Species.create!(latin_name: "Corylus avellana", height_max_cm: 600)
    Plant::Species.create!(latin_name: "Malus sylvestris", audited_at: Time.current)
    Plant::Species.create!(latin_name: "Prunus spinosa", hardiness: "zone-4")

    documented = Plant::Species.documented.to_a
    assert_equal 3, documented.size
    assert documented.all? { |s| Plant::Knowledge.assessed?(s) }
    assert_equal 1, Plant::Species.undocumented.count
    assert_not Plant::Knowledge.assessed?(Plant::Species.undocumented.first)
  end
end

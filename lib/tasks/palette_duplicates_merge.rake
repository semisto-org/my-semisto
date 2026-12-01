# Fusionne les specimens en double d'une même palette.
#
#   bin/rails conceptio:merge_palette_duplicates          # rapport seul (aucune écriture)
#   bin/rails conceptio:merge_palette_duplicates APPLY=1  # écrit
#
# Pourquoi : la garde anti-doublon du tiroir pépinière (ISC-491) est arrivée
# APRÈS l'import legacy. En production, 26 paires portent le même nom dans le
# même projet — « Amelanchier alnifolia » trois fois sur un même jardin. Le
# designer compte alors ses plants deux fois, et le devis les chiffre deux fois.
# Décision de Michael du 2026-08-12 (fiche de décisions, réponse 11) : « fusionne
# — une ligne, quantités additionnées ».
#
# Ce que la fusion fait, et rien d'autre :
#   • le survivant garde son identité (recording, titre, commentaires, activité) ;
#   • sa quantité devient la SOMME du groupe ;
#   • ses champs VIDES se remplissent depuis les doublons (jamais l'inverse : on
#     n'écrase aucune saisie du survivant) ;
#   • les lignes de composition, les marqueurs posés sur le plan et les plantes
#     du suivi de vie sont ré-attribués au survivant — aucun orphelin ;
#   • les doublons partent à la CORBEILLE de la spine, pas à la destruction : une
#     fusion de masse doit pouvoir se défaire.
#
# Ce qu'elle REFUSE de faire, en le disant :
#   • fusionner des lignes de strates différentes (même nom, deux strates = une
#     intention, pas un doublon) ;
#   • fusionner quand l'une des lignes est ÉCARTÉE et l'autre non (quelqu'un a
#     tranché sur l'une des deux ; deviner laquelle serait effacer sa décision).
#
# Le survivant est la ligne la plus RICHE : rattachée au catalogue d'abord, puis
# celle qui porte le plus de champs remplis, puis la plus ancienne.
namespace :conceptio do
  desc "Fusionne les specimens de palette en double dans un même projet. APPLY=1 pour écrire."
  task merge_palette_duplicates: :environment do
    apply = ENV["APPLY"].present?

    # Champs métier consolidables. `quantity` est traité à part (somme) et
    # `external_variety_id` est ignoré (stub déprécié).
    FILLABLE = %w[
      common_name supplier conditioning lead_time planting_period soil_preparation
      protection pruning first_year_watering recurring_care productivity notes
      products target_density unit_price_cents harvest_months variety_id species_id
    ].freeze
    blank_value = ->(value) { value.nil? || value == "" || value == 0 || value == [] }

    groupes = Recording.active.where(recordable_type: "PaletteItem").preload(:recordable)
                       .group_by { |r| [ r.bucket_id, r.recordable.name.to_s.strip.downcase ] }
                       .select { |_key, recs| recs.size > 1 }

    fusionnes, conflits, lignes_deplacees = 0, [], 0

    groupes.each do |(bucket_id, nom), recordings|
      items = recordings.map(&:recordable)

      if items.map(&:strata).uniq.size > 1
        conflits << "« #{nom} » (projet #{bucket_id}) : #{items.map(&:strata).uniq.join(' / ')} — strates différentes"
        next
      end
      if items.map { |i| i.status == "discarded" }.uniq.size > 1
        conflits << "« #{nom} » (projet #{bucket_id}) : une ligne écartée, l'autre non"
        next
      end

      survivant_recording = recordings.min_by do |r|
        item = r.recordable
        [ item.variety_id || item.species_id ? 0 : 1,
          -FILLABLE.count { |f| !blank_value.call(item.public_send(f)) },
          r.id ]
      end
      survivant = survivant_recording.recordable
      perdants = recordings - [ survivant_recording ]

      total = items.sum { |i| i.quantity.to_i }
      remplissages = {}
      FILLABLE.each do |champ|
        next unless blank_value.call(survivant.public_send(champ))
        donneur = perdants.map(&:recordable).find { |i| !blank_value.call(i.public_send(champ)) }
        remplissages[champ] = donneur.public_send(champ) if donneur
      end

      perdus_ids = perdants.map { |r| r.recordable_id }
      compositions = PatchItem.where(palette_item_id: perdus_ids).count
      marqueurs = PlantMarker.where(palette_item_id: perdus_ids).count
      plantes = PlantRecord.where(palette_item_id: perdus_ids).count
      lignes_deplacees += compositions + marqueurs + plantes

      puts "« #{survivant.name} » (projet #{bucket_id}) : #{recordings.size} lignes → 1"
      puts "    quantité #{items.map { |i| i.quantity.to_i }.join(' + ')} = #{total}"
      puts "    champs repris des doublons : #{remplissages.keys.join(', ')}" if remplissages.any?
      puts "    ré-attribution : #{compositions} composition(s), #{marqueurs} marqueur(s), #{plantes} plante(s) suivie(s)" if (compositions + marqueurs + plantes).positive?

      if apply
        ActiveRecord::Base.transaction do
          survivant.update!(remplissages.merge(quantity: total))
          PatchItem.where(palette_item_id: perdus_ids).update_all(palette_item_id: survivant.id)
          PlantMarker.where(palette_item_id: perdus_ids).update_all(palette_item_id: survivant.id)
          PlantRecord.where(palette_item_id: perdus_ids).update_all(palette_item_id: survivant.id)
          perdants.each(&:trash!)
        end
      end
      fusionnes += 1
    end

    puts ""
    puts "Groupes de doublons : #{groupes.size}"
    puts "  fusionnés : #{fusionnes}#{apply ? ' (ÉCRITS)' : ' (simulation — relancer avec APPLY=1)'}"
    puts "  lignes ré-attribuées : #{lignes_deplacees}"
    puts "  refusés (à regarder à la main) : #{conflits.size}"
    conflits.first(10).each { |c| puts "    #{c}" }
    puts "  (les doublons partent à la corbeille du projet — restaurables.)"
  end
end

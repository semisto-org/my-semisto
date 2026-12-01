# Rend aux specimens de palette le cultivar que l'import legacy avait perdu.
#
#   bin/rails conceptio:restore_palette_varieties          # rapport seul
#   bin/rails conceptio:restore_palette_varieties APPLY=1  # écrit
#
# Pourquoi : la table legacy `design_project_palette_items` portait
# `variety_name` — le premier importeur (7b.3) ne l'a pas reprise. Le 2026-08-12,
# le rapport de fusion des doublons a mis le nez dessus : sur Daverdisse, six
# lignes « Rubus idaeus » rigoureusement identiques dans Terranova étaient, dans
# l'ancienne app, Fallgold, Glen Dee, Tulamagic, Héritage, Autumn Bliss et une
# sans cultivar. Fusionner aurait écrasé un plan de plantation ; c'est la
# vérification avant écriture qui l'a évité. Michael le signalait le même soir :
# « il faudra pouvoir spécifier la variété de certains spécimens ».
#
# Deux façons de rendre le cultivar, dans cet ordre :
#   1. **rattachement** à la `Plant::Variety` du catalogue quand elle existe pour
#      cette espèce (le lien vaut mieux que le texte : il ouvre la fiche) ;
#   2. **nom latin complet** sinon — `Rubus idaeus 'Fallgold'`, la convention que
#      le tiroir pépinière applique déjà. Le cultivar reste lisible et le
#      specimen garde son espèce.
#
# La correspondance passe par `LegacyRef` : la clé du fichier est l'`id` de la
# ligne legacy. Idempotente — un specimen qui porte déjà son cultivar est laissé
# tel quel.
namespace :conceptio do
  desc "Rend aux specimens de palette le cultivar perdu à l'import legacy (db/repairs/legacy_palette_varieties.yml). APPLY=1 pour écrire."
  task restore_palette_varieties: :environment do
    apply = ENV["APPLY"].present?
    chemin = Rails.root.join("db/repairs/legacy_palette_varieties.yml")
    mapping = YAML.load_file(chemin)

    refs = LegacyRef.where(legacy_table: "design_project_palette_items",
                           legacy_id: mapping.keys.map(&:to_s), new_type: "PaletteItem")
                    .index_by { |r| r.legacy_id.to_s }
    items = PaletteItem.where(id: refs.values.map(&:new_id)).index_by(&:id)

    rattaches, nommes, deja, absents, inconnus = 0, 0, 0, 0, []

    mapping.each do |legacy_id, infos|
      ref = refs[legacy_id.to_s]
      if ref.nil?
        absents += 1
        next
      end
      item = items[ref.new_id]
      next if item.nil?

      cultivar = infos["variety"].to_s.strip
      next if cultivar.blank?

      if item.variety_id.present? || item.name.to_s.include?("'")
        deja += 1
        next
      end

      espece = item.species || Plant::Species.where("LOWER(TRIM(latin_name)) = ?", infos["species"].to_s.strip.downcase).first
      variete = espece && Plant::Variety.where(species_id: espece.id)
                                       .where("LOWER(TRIM(latin_name)) LIKE ?", "%#{cultivar.downcase}%").first

      if variete
        item.update!(variety: variete) if apply
        rattaches += 1
      else
        complet = "#{infos['species']} '#{cultivar}'"
        item.update!(name: complet) if apply
        nommes += 1
        inconnus << complet
      end
    end

    puts "Cultivars du fichier : #{mapping.size}"
    puts "  rattachés au catalogue : #{rattaches}#{apply ? ' (ÉCRITS)' : ''}"
    puts "  écrits en nom latin complet : #{nommes}#{apply ? ' (ÉCRITS)' : ''}"
    puts "  déjà porteurs d'un cultivar : #{deja}"
    puts "  lignes legacy sans correspondance en base : #{absents}"
    puts "  (simulation — relancer avec APPLY=1)" unless apply
    puts "  échantillon hors catalogue : #{inconnus.first(8).inspect}" if inconnus.any?
  end
end

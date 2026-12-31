# Rattache à leur espèce les specimens de palette qui n'ont QUE son nom latin.
#
#   bin/rails conceptio:link_palette_species          # rapport seul (aucune écriture)
#   bin/rails conceptio:link_palette_species APPLY=1  # écrit
#
# Pourquoi : jusqu'au 2026-08-11, ajouter une ESPÈCE depuis le tiroir pépinière
# créait un specimen sans lien — `variety_id` nil, pas de `species_id` (la colonne
# n'existait pas) — donc « non rattaché au catalogue » et toutes les colonnes
# botaniques à « — », alors que la fiche vit sur `plant_species`. Les imports
# legacy ont la même forme : un nom latin, pas de lien.
#
# IDEMPOTENT et prudent : ÉGALITÉ du nom latin, rien d'autre. Aucune
# approximation, aucune correspondance sur le nom commun, aucun choix parmi
# plusieurs homonymes — un lien inventé serait pire que pas de lien, parce qu'il
# ferait lire au designer la fiche d'une AUTRE plante. Ce qui ne se résout pas
# reste tel quel et se compte dans le rapport.
#
# L'égalité IGNORE LA CASSE depuis le 2026-08-12 (décision 10 de Michael). Le
# premier passage laissait dehors huit specimens de production qui ne se
# distinguaient de leur espèce que par une majuscule (« dianthus barbatus »,
# « Phragmites Australis », « hemerocallis »…). Sur un binôme latin la
# capitalisation est canonique — Genus species — donc comparer sans elle reste
# une correspondance EXACTE : on ne devine rien, on cesse seulement de tenir une
# faute de frappe pour une autre plante. Le garde-fou d'ambiguïté est intact :
# deux espèces qui ne diffèrent que par la casse restent un cas non résolu.
namespace :conceptio do
  desc "Rattache les specimens de palette à leur espèce Planto (nom latin strictement égal). APPLY=1 pour écrire."
  task link_palette_species: :environment do
    apply = ENV["APPLY"].present?
    orphaned = PaletteItem.where(variety_id: nil, species_id: nil).to_a

    names = orphaned.filter_map { |item| item.name.presence&.strip&.downcase }.uniq
    by_name = Plant::Species.where("LOWER(TRIM(latin_name)) IN (?)", names.presence || [ "" ])
                            .group_by { |species| species.latin_name.to_s.strip.downcase }
    resolved, ambiguous, unknown = [], [], []

    orphaned.each do |item|
      candidates = by_name[item.name.to_s.strip.downcase] || []
      case candidates.size
      when 1 then resolved << [ item, candidates.first ]
      when 0 then unknown << item
      else ambiguous << [ item, candidates ]
      end
    end

    resolved.each { |item, species| item.update!(plant_species: species) } if apply

    puts "Specimens sans rattachement : #{orphaned.size}"
    puts "  résolus par nom latin exact : #{resolved.size}#{apply ? ' (ÉCRITS)' : ' (simulation — relancer avec APPLY=1)'}"
    puts "  ambigus (plusieurs espèces portent ce nom) : #{ambiguous.size}"
    ambiguous.first(10).each { |item, c| puts "    « #{item.name} » → #{c.map(&:id).inspect}" }
    puts "  sans correspondance au catalogue : #{unknown.size}"
    puts "    #{unknown.filter_map(&:name).uniq.first(10).inspect}" if unknown.any?
    puts "  (un specimen saisi à la main hors catalogue est LÉGITIME — « — » est sa vérité.)"
  end
end

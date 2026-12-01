# #248 — renomme les recordings d'outils encore porteurs d'un titre par défaut
# ANGLAIS (données importées / créées avant la bascule FR des défauts) vers le
# titre FR canonique.
#
#   bin/rails tools:rename_default_titles
#
# IDEMPOTENT et NON destructif : égalité STRICTE du titre uniquement — un titre
# personnalisé (« Message Board Q3 ») n'est jamais touché. Rejouable sans effet
# une fois les titres passés au FR. Chaque type de recordable d'outil n'existe que
# comme racine d'outil, donc scoper par recordable_type ne touche que des outils.
namespace :tools do
  desc "Renomme les titres d'outils par défaut anglais vers le canon FR (#248). Idempotent, égalité stricte."
  task rename_default_titles: :environment do
    renames = {
      "MessageBoard" => [ "Message Board",  "Tableau de messages" ],
      "CardTable"    => [ "Card Table",     "Tableau de cartes" ],
      "Vault"        => [ "Docs & Files",   "Docs et fichiers" ],
      "Inbox"        => [ "Email Forwards", "Transferts d'e-mails" ]
    }
    total = 0
    renames.each do |type, (old_title, new_title)|
      scope = Recording.where(recordable_type: type, title: old_title)
      count = scope.count
      scope.find_each { |rec| rec.update!(title: new_title) }
      total += count
      puts "#{type} : #{count} recording(s) renommé(s) « #{old_title} » → « #{new_title} »"
    end
    puts "Terminé — #{total} recording(s) renommé(s) au total."
  end
end

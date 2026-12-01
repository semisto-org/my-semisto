# ISC-163 — le choix « Événements » / « Événements et tâches » doit SURVIVRE à la
# visite. Chez Basecamp, « Choose what to show… » ouvre une modale à boutons radio
# avec un bouton « Save » : le choix est enregistré. Chez nous il vivait dans
# l'URL, donc quitter l'écran l'oubliait — quelqu'un qui veut ses tâches sur son
# calendrier devait le redemander à chaque visite.
#
# Par UTILISATEUR, pas par calendrier : « qu'est-ce que JE veux voir » n'a pas à
# changer ce que les autres voient. Une clé par calendrier (« schedule:<id> » ou
# « general »), parce qu'on peut vouloir les tâches sur le calendrier d'un
# chantier et pas sur celui du hub.
class AddCalendarShowsToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :calendar_shows, :jsonb, default: {}, null: false
  end
end

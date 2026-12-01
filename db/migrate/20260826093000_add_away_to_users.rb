# #823 — « Out of Office » : une absence DATÉE et VISIBLE des autres.
#
# Il y avait le silence (Shhh) et les heures calmes ; les deux disent « ne me
# dérange pas maintenant » et ne se voient que de l'intérieur. Aucun des deux ne
# dit « je suis en congé jusqu'au 12 » aux coéquipiers. Pour un collectif où
# chacun est là deux jours par semaine, c'est l'information qui manquait le plus.
#
# Trois colonnes sur `users` et non une table : une personne a UNE absence à la
# fois dans cette v1 (le périmètre de l'issue), et l'écran qui la lit est
# l'avatar — rendu des dizaines de fois par page. Une jointure par avatar pour
# une donnée qui tient en trois colonnes serait un mauvais échange.
class AddAwayToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :away_from, :date
    add_column :users, :away_until, :date
    add_column :users, :away_message, :string
  end
end

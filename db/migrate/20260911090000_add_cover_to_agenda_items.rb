# ISC-1060 (#1168) — un point de l'ordre du jour porte un ÉTAT PROPRE, « traité »,
# indépendant du curseur de la réunion.
#
# Trois colonnes, et chacune répond à une question que le curseur ne savait pas
# poser. QUAND le point a été marqué traité (`covered_at` porte aussi l'état —
# `covered?` s'en dérive, jamais une colonne d'état de plus à désynchroniser,
# même règle que `meeting_started_at` et `cancelled_at`), QUI l'a marqué, et
# — `addressed_at` — si le point a un jour été le point COURANT de la réunion.
#
# Cette troisième colonne n'est pas du confort : ISC-1063 demande que la matière
# du compte rendu distingue un point traité EN SÉANCE d'un point traité HORS
# SÉANCE, et l'issue définit elle-même le second comme « `covered_at` posé alors
# que le point n'a jamais été courant ». Sans trace du passage du curseur, cette
# distinction n'est pas dérivable : le curseur n'a qu'une position, pas une
# histoire. `addressed_at` est posé la PREMIÈRE fois qu'un point devient courant
# et ne s'efface jamais — c'est un fait du passé, pas un état.
class AddCoverToAgendaItems < ActiveRecord::Migration[8.1]
  def change
    add_column :agenda_items, :covered_at, :datetime
    add_column :agenda_items, :addressed_at, :datetime
    add_reference :agenda_items, :covered_by, null: true, foreign_key: { to_table: :users }
    # Le compteur « n/N points traités » et le scope `.uncovered` (le curseur
    # cherche le premier point non traité en aval) lisent cette colonne à chaque
    # rendu d'ordre du jour : index partiel, les traités sont la minorité.
    add_index :agenda_items, :covered_at, where: "covered_at IS NOT NULL"
  end
end

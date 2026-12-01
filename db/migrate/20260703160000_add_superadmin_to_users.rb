# ISC-237 (amorce) — drapeau superadmin réseau. Posé uniquement par seed/console
# ou par un superadmin existant (aucune route d'auto-promotion). Défaut false.
class AddSuperadminToUsers < ActiveRecord::Migration[8.1]
  def change
    add_column :users, :superadmin, :boolean, default: false, null: false
  end
end

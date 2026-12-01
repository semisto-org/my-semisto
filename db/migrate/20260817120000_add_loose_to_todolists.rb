# ISC-598 — les tâches LIBRES (parité basecamp.com/5) vivent dans UNE todolist
# système par todoset, cachée en tant que liste. Le drapeau vit sur `todolists`
# (pas sur `recordings`) : c'est une nature du recordable, comme `tracked_on_hill`.
class AddLooseToTodolists < ActiveRecord::Migration[8.1]
  def change
    add_column :todolists, :loose, :boolean, default: false, null: false
  end
end

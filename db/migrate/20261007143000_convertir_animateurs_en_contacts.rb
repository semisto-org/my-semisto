# Les animateurs d'une formation, les formateurs par défaut d'un type et les
# animateurs d'une séance passent d'ids d'utilisateurs à des ids de contacts
# (2026-10-07, Michael). Le détail est dans `AnimateursEnContacts`.
class ConvertirAnimateursEnContacts < ActiveRecord::Migration[8.1]
  def up
    ::FacilitatorsAsContacts.call
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end
end

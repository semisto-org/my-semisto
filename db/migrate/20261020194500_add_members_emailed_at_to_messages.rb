# Les nouvelles du mois partent par e-mail aux membres (Michael, 2026-10-20).
# `members_emailed_at` est le verrou d'un envoi unique : une nouvelle corrigée
# après publication ne repart pas. Les nouvelles déjà publiées avant ce jour
# sont marquées comme envoyées — le déploiement n'écrit à personne.
class AddMembersEmailedAtToMessages < ActiveRecord::Migration[8.1]
  def up
    add_column :messages, :members_emailed_at, :datetime

    execute <<~SQL
      UPDATE messages SET members_emailed_at = messages.created_at
      FROM message_categories mc
      WHERE mc.id = messages.message_category_id
        AND LOWER(mc.name) = LOWER('Nouvelles du mois')
    SQL
  end

  def down
    remove_column :messages, :members_emailed_at
  end
end

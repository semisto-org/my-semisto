# Coupure temporaire du digest quotidien par email (décision Michael 2026-07-23) :
# flag par utilisateur, défaut FALSE (personne ne le reçoit), réactivé uniquement
# pour Michael. Pas d'UI de réglage pour l'instant — décision d'admin.
class AddDailyDigestEnabledToUsers < ActiveRecord::Migration[8.1]
  def up
    add_column :users, :daily_digest_enabled, :boolean, default: false, null: false
    # Michael garde le digest (ses adresses connues, selon l'environnement).
    execute <<~SQL
      UPDATE users SET daily_digest_enabled = TRUE
      WHERE email_address IN ('michael@brasseur.exemple.org', 'm.brasseur@exemple.org')
    SQL
  end

  def down
    remove_column :users, :daily_digest_enabled
  end
end

# #1077 — LA RELANCE D'ACOMPTE EST ACTIVE PAR DÉFAUT, et elle le dit.
#
# `TrainingType#email_enabled?` répond `true` quand la clé est absente : côté
# comportement, la relance partirait donc déjà sur les types existants. Mais l'écran
# de réglages rend une case à cocher par clé, et une case dont l'état vient d'un
# défaut implicite se décoche mal (le formulaire réécrit tout le hash). Poser la clé
# rend l'état EXPLICITE — ce que l'écran affiche est ce que la base porte.
class EnableDepositReminderOnTrainingTypes < ActiveRecord::Migration[8.1]
  def up
    execute(<<~SQL.squish)
      UPDATE training_types
         SET email_settings = email_settings || '{"deposit_reminder": true}'::jsonb
       WHERE NOT (email_settings ? 'deposit_reminder')
    SQL
  end

  def down
    execute("UPDATE training_types SET email_settings = email_settings - 'deposit_reminder'")
  end
end

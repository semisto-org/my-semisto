# Academio (emails automatiques) — chaque TYPE d'activité active/désactive les emails
# du cycle de vie (confirmation, rappel, relance solde, feedback) pour ses activités.
# Modèle opt-out : une clé absente = activée.
class AddEmailSettingsToTrainingTypes < ActiveRecord::Migration[8.1]
  def change
    add_column :training_types, :email_settings, :jsonb, default: {}, null: false
  end
end

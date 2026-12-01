# 2026-10-24 — LES EMAILS ÉCRITS AUX PARTICIPANT·ES d'une session Academy, depuis
# l'onglet « Emails » de la formation (infos pratiques, changement de lieu…).
#
# Un message part en UNE fois, comme depuis Gmail : soit adresses visibles (À :
# tout le monde, pour qu'un « répondre à tous » ait du sens), soit en Cci (À :
# formations@, les participant·es en copie cachée). Il part de formations@semisto.org
# par l'API Gmail quand le jeton est là (il apparaît alors dans ses Envoyés), sinon
# par le mailer de l'app avec copie à formations@.
#
# `training_message_recipients` garde QUI l'a reçu — et qui a été décoché à
# l'envoi (`excluded`). C'est ce qui permet le RATTRAPAGE : une personne
# inscrite après un envoi n'a aucune ligne, et l'écran propose de lui renvoyer
# ce qu'elle a manqué (`catch_up`).
class CreateTrainingMessages < ActiveRecord::Migration[8.1]
  def change
    create_table :training_messages do |t|
      t.references :hub, null: false, foreign_key: true
      t.references :project, null: false, foreign_key: true
      t.references :author, null: false, foreign_key: { to_table: :users }
      # « Repartir d'un email » : le message d'origine, gardé pour l'historique.
      t.references :source_message, foreign_key: { to_table: :training_messages }
      t.string :subject, null: false
      t.string :recipients_mode, null: false, default: "bcc"
      t.string :cc_addresses, array: true, null: false, default: []
      t.string :status, null: false, default: "sending"
      t.string :channel
      t.string :gmail_message_id
      t.text :error
      t.datetime :sent_at
      t.timestamps
    end
    add_index :training_messages, %i[project_id created_at]

    create_table :training_message_recipients do |t|
      t.references :training_message, null: false, foreign_key: true
      t.references :participant, null: false, foreign_key: true
      t.string :email
      t.boolean :excluded, null: false, default: false
      t.boolean :catch_up, null: false, default: false
      t.datetime :sent_at
      t.timestamps
    end
    add_index :training_message_recipients, %i[training_message_id participant_id], unique: true,
              name: "index_training_message_recipients_unique"
  end
end

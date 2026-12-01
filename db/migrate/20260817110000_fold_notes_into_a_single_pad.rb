# « Mes notes » devient LE bloc-notes (demande Michael, 2026-08-17) — parité
# Basecamp : le panneau de la barre du bas EST un éditeur unique, auto-sauvegardé,
# pas une liste de notes titrées. Un seul pad par (user, hub), donc :
#
#   1. Les notes existantes d'un même couple (user, hub) sont FUSIONNÉES dans la
#      plus ancienne, du plus vieux au plus récent, séparées d'un filet — le titre,
#      quand il existait, devient une ligne forte en tête de son fragment. Rien
#      n'est jeté : un pad, c'est du texte qu'on retrouve.
#   2. `title` disparaît : le pad n'a pas de titre, c'est un espace, pas un document.
#   3. Index UNIQUE (hub_id, user_id) : la règle « un pad » vit en base, pas
#      seulement dans le `first_or_create` du modèle.
class FoldNotesIntoASinglePad < ActiveRecord::Migration[8.1]
  # Modèles figés : la migration ne doit pas dépendre de l'avenir de Note.
  class MigrationNote < ActiveRecord::Base
    self.table_name = "notes"
  end

  class MigrationRichText < ActiveRecord::Base
    self.table_name = "action_text_rich_texts"
  end

  def up
    MigrationNote.group(:user_id, :hub_id).count.each do |(user_id, hub_id), count|
      next if count <= 1

      notes = MigrationNote.where(user_id:, hub_id:).order(:id).to_a
      pad = notes.shift

      fragments = ([ pad ] + notes).map do |note|
        body = MigrationRichText.find_by(record_type: "Note", record_id: note.id, name: "body")
        titre = note.title.present? ? "<p><strong>#{ERB::Util.html_escape(note.title)}</strong></p>" : ""
        titre + body&.body.to_s
      end

      pad_body = MigrationRichText.find_or_initialize_by(record_type: "Note", record_id: pad.id, name: "body")
      pad_body.update!(body: fragments.reject(&:blank?).join("<hr>"))

      MigrationRichText.where(record_type: "Note", record_id: notes.map(&:id), name: "body").delete_all
      MigrationNote.where(id: notes.map(&:id)).delete_all
    end

    remove_column :notes, :title
    add_index :notes, [ :hub_id, :user_id ], unique: true
  end

  def down
    remove_index :notes, [ :hub_id, :user_id ]
    add_column :notes, :title, :string
  end
end

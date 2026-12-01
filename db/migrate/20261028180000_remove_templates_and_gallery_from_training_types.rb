# Types d'activité (Michael, 2026-10-28) : les gabarits « Tâches », « Checklist »
# et la « Galerie (URLs) » quittent le type — les workflows (#1729, #1732) font
# désormais le travail des gabarits.
#
# Rien ne se perd : avant de supprimer les colonnes, ce qu'un type portait encore
# est recopié à la fin de ses Notes (texte riche, ActionText), sous un titre par
# champ. Un type aux trois listes vides n'est pas touché.
class RemoveTemplatesAndGalleryFromTrainingTypes < ActiveRecord::Migration[8.1]
  FIELDS = {
    "task_templates" => "Tâches (ancien gabarit)",
    "checklist_template" => "Checklist (ancien gabarit)",
    "photo_gallery" => "Galerie (anciennes URLs)"
  }.freeze

  def up
    rows = select_all(<<~SQL.squish).to_a
      SELECT id, task_templates, checklist_template, photo_gallery FROM training_types
      WHERE task_templates <> '[]'::jsonb OR checklist_template <> '[]'::jsonb OR photo_gallery <> '[]'::jsonb
    SQL

    rows.each do |row|
      html = FIELDS.filter_map do |column, title|
        items = Array(JSON.parse(row[column].to_s.presence || "[]")).map(&:to_s).reject(&:blank?)
        next if items.empty?

        list = items.map { |item| "<li>#{ERB::Util.html_escape(item)}</li>" }.join
        "<h3>#{title}</h3><ul>#{list}</ul>"
      end.join
      next if html.empty?

      append_to_notes(row["id"], html)
    end

    remove_column :training_types, :task_templates
    remove_column :training_types, :checklist_template
    remove_column :training_types, :photo_gallery
  end

  def down
    add_column :training_types, :task_templates, :jsonb, default: [], null: false
    add_column :training_types, :checklist_template, :jsonb, default: [], null: false
    add_column :training_types, :photo_gallery, :jsonb, default: [], null: false
  end

  private

  def append_to_notes(type_id, html)
    existing = select_one(<<~SQL.squish)
      SELECT id, body FROM action_text_rich_texts
      WHERE record_type = 'TrainingType' AND record_id = #{type_id.to_i} AND name = 'notes'
    SQL

    if existing
      execute <<~SQL.squish
        UPDATE action_text_rich_texts
        SET body = #{quote(existing["body"].to_s + html)}, updated_at = NOW()
        WHERE id = #{existing["id"].to_i}
      SQL
    else
      execute <<~SQL.squish
        INSERT INTO action_text_rich_texts (record_type, record_id, name, body, created_at, updated_at)
        VALUES ('TrainingType', #{type_id.to_i}, 'notes', #{quote(html)}, NOW(), NOW())
      SQL
    end
  end
end

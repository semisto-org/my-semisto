# 2026-10-23 — le descriptif d'un carnet passe en texte riche (Michael : « pour
# tous les descriptifs, toujours, un éditeur wysiwyg »). Les descriptifs déjà
# saisis en texte brut sont recopiés dans ActionText, paragraphe par paragraphe,
# avant que la colonne ne parte.
class CarnetDescriptionRichText < ActiveRecord::Migration[8.1]
  def up
    select_rows("SELECT id, description FROM carnets WHERE description <> ''").each do |id, text|
      html = text.split(/\n{2,}/).map { |para| "<div>#{ERB::Util.html_escape(para).gsub("\n", "<br>")}</div>" }.join
      execute <<~SQL
        INSERT INTO action_text_rich_texts (name, body, record_type, record_id, created_at, updated_at)
        VALUES ('description', #{quote(html)}, 'Carnet', #{id.to_i}, NOW(), NOW())
      SQL
    end
    remove_column :carnets, :description
  end

  def down
    add_column :carnets, :description, :text, null: false, default: ""
    execute "DELETE FROM action_text_rich_texts WHERE record_type = 'Carnet' AND name = 'description'"
  end
end

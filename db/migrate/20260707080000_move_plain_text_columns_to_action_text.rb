# Règle produit (Michael, 2026-07-07) : tout contenu libre s'édite en Trix — les
# colonnes texte qui recevaient du HTML TipTap importé du legacy (affiché en code
# brut dans l'UI) déménagent dans ActionText, puis disparaissent pour qu'aucun
# écrivain silencieux ne continue de les remplir. Les valeurs déjà HTML partent
# telles quelles ; le texte brut est échappé et ses retours à la ligne préservés.
# Exclusions assumées : descriptions botaniques (le tableur Planto est l'éditeur
# canon, #242) et champs-listes machine-parsés (packing_list, checklists, galeries).
class MovePlainTextColumnsToActionText < ActiveRecord::Migration[8.1]
  FIELDS = [
    [ "Project",       "projects",         "description",        "description" ],
    [ "Contact",       "contacts",         "notes",              "notes" ],
    [ "Participant",   "participants",     "internal_note",      "internal_note" ],
    [ "Revenue",       "revenues",         "notes",              "notes" ],
    [ "Expense",       "expenses",         "notes",              "notes" ],
    [ "Draft",         "drafts",           "body",               "body" ],
    [ "CloudLink",     "cloud_links",      "notes",              "notes" ],
    [ "ScheduleEntry", "schedule_entries", "accommodation_info", "accommodation_info" ],
    [ "ScheduleEntry", "schedule_entries", "meals_info",         "meals_info" ]
  ].freeze

  def up
    FIELDS.each do |record_type, table, column, rich_name|
      say_with_time "#{table}.#{column} → ActionText (#{record_type}##{rich_name})" do
        moved = 0
        select_rows("SELECT id, #{column} FROM #{table} WHERE #{column} IS NOT NULL AND #{column} <> ''").each do |id, value|
          body = value.include?("<") ? value : "<div>#{ERB::Util.html_escape(value).gsub(/\r?\n/, '<br>')}</div>"
          execute <<~SQL
            INSERT INTO action_text_rich_texts (name, body, record_type, record_id, created_at, updated_at)
            VALUES (#{quote(rich_name)}, #{quote(body)}, #{quote(record_type)}, #{quote(id)}, NOW(), NOW())
            ON CONFLICT (record_type, record_id, name) DO NOTHING
          SQL
          moved += 1
        end
        moved
      end
      remove_column table, column
    end
  end

  def down
    raise ActiveRecord::IrreversibleMigration
  end

  private

  def quote(value) = connection.quote(value)
end

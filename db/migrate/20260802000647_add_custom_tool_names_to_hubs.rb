# « Rename project tools » — leur écran d'Adminland, relevé le 2026-08-02 :
# « Change the default project tool names here. If you prefer "Announcements"
# over "Message Board", for instance, rename the tool and the new name will be
# used moving forward. Changes won't affect existing projects and templates. »
#
# Un hash plutôt qu'une table : treize types, une chaîne chacun, aucun autre
# attribut. Une table apporterait ses migrations et ses jointures pour rien.
class AddCustomToolNamesToHubs < ActiveRecord::Migration[8.1]
  def change
    add_column :hubs, :custom_tool_names, :jsonb, null: false, default: {}
  end
end

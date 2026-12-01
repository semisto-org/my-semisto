# Epic #1014 (ISC-843) — l'outil `plan` s'appelle désormais « Conception » : il
# n'est plus « le plan du terrain » mais la porte de toute la conception d'un
# projet design (phase, chiffres, porteurs, éditeur, analyse, devis, suivi).
#
# Le nom par défaut vient de `ui.tool_plan`, qui dit maintenant « Conception ».
# Mais `install_tool!` a FIGÉ l'ancien nom à deux endroits sur les outils déjà
# posés : `tools.name` (l'override d'instance) et le titre du recording racine.
# Sans cette migration, un projet existant garderait éternellement une tuile
# « Plan » pendant qu'un projet neuf afficherait « Conception » — deux noms pour
# le même outil, exactement ce que la table `ui.tool_*` existe pour éviter.
#
# On ne touche QUE le nom d'origine (« Plan ») : un outil que quelqu'un a
# délibérément renommé (« Plan du verger nord ») garde son nom. `tools.name`
# repasse à NULL plutôt qu'à « Conception » — c'est ce que veut dire « pas
# d'override » : l'outil suivra désormais le défaut du hub et la clé i18n, y
# compris si le libellé rebouge.
class RenamePlanToolsToConception < ActiveRecord::Migration[8.1]
  def up
    say_with_time "outils `plan` nommés « Plan » → défaut (« Conception »)" do
      Tool.where(kind: "plan", name: "Plan").update_all(name: nil)
    end
    say_with_time "titres des racines `Concept` nommées « Plan » → « Conception »" do
      Recording.where(recordable_type: "Concept", title: "Plan")
               .where(id: Tool.where(kind: "plan").select(:root_recording_id))
               .update_all(title: "Conception")
    end
  end

  def down
    Recording.where(recordable_type: "Concept", title: "Conception")
             .where(id: Tool.where(kind: "plan").select(:root_recording_id))
             .update_all(title: "Plan")
  end
end

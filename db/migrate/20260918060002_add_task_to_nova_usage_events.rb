# ISC-1181 (#1186) — LA TÂCHE D'UN APPEL À NOVA.
#
# Le modèle était déjà enregistré (B5) ; ce qu'il manquait, c'est POURQUOI
# l'appel a eu lieu. Trois tâches partagent désormais le même modèle Fable — la
# rédaction d'une issue, le mot de livraison, le relais d'une question — et sans
# cette colonne, une facture Adminland qui triple ne dit pas laquelle a triplé.
#
# Nullable, sans valeur par défaut : les appels d'avant cette tranche n'ont pas
# de tâche, et leur en inventer une les ferait compter dans un total faux.
#
# RENUMÉROTÉE le 2026-09-20 : cette migration et `enable_time_tracking_on_design_projects`
# (#1284) portaient toutes deux le numéro 20260918060000 — deux PR nées le même jour,
# fusionnées à deux minutes d'écart le 19/09 au soir. Rails refuse de démarrer une suite
# avec deux versions identiques (`DuplicateMigrationVersionError`), donc plus aucun test
# ne tournait sur `main`. La prod, elle, a démarré ; laquelle des deux y est enregistrée
# sous 20260918060000, on ne le sait pas d'ici. Alors les deux deviennent IDEMPOTENTES et
# prennent un numéro neuf : quel que soit l'état de la base, le prochain `db:prepare`
# converge sans rien casser — un `add_column` sur une colonne déjà là serait un
# `PG::DuplicateColumn`, et le conteneur (`bash -e`) ne redémarrerait plus.
class AddTaskToNovaUsageEvents < ActiveRecord::Migration[8.1]
  def up
    add_column :nova_usage_events, :task, :string unless column_exists?(:nova_usage_events, :task)
    add_index :nova_usage_events, [ :task, :created_at ] unless index_exists?(:nova_usage_events, [ :task, :created_at ])
  end

  def down
    remove_index :nova_usage_events, [ :task, :created_at ] if index_exists?(:nova_usage_events, [ :task, :created_at ])
    remove_column :nova_usage_events, :task if column_exists?(:nova_usage_events, :task)
  end
end

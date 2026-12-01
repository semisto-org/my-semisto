# Sérialisation API d'une ligne du journal des pièces (audit comptable
# 2026-10-20). `changeset` : { champ => [avant, après] } ; `snapshot` : la pièce
# entière au moment de sa suppression (justificatifs conservés compris).
class FinanceAuditEventResource
  include Alba::Resource

  root_key :event, :events

  attributes :id, :sequence, :auditable_type, :auditable_id, :piece_reference, :structure_id,
             :action, :changeset, :snapshot, :reason, :user_id, :actor_name, :source,
             :prev_hash, :entry_hash, :created_at
end

# #389 — les pièces jointes des dépenses/recettes passent de `has_one_attached
# :document` à `has_many_attached :documents`. ActiveStorage stocke le nom de
# l'association dans `active_storage_attachments.name` : il suffit de le renommer
# pour que les pièces déjà attachées restent visibles, sans toucher aux blobs.
class RenameFinanceDocumentAttachments < ActiveRecord::Migration[8.1]
  def up
    execute <<~SQL
      UPDATE active_storage_attachments
      SET name = 'documents'
      WHERE name = 'document' AND record_type IN ('Expense', 'Revenue')
    SQL
  end

  def down
    # Retour en mono-pièce : on ne garde que la PREMIÈRE pièce de chaque
    # enregistrement sous le nom `document`. Les suivantes n'ont pas de place dans
    # l'ancien schéma — on les laisse sous `documents` plutôt que de les détruire.
    execute <<~SQL
      UPDATE active_storage_attachments SET name = 'document'
      WHERE id IN (
        SELECT DISTINCT ON (record_type, record_id) id
        FROM active_storage_attachments
        WHERE name = 'documents' AND record_type IN ('Expense', 'Revenue')
        ORDER BY record_type, record_id, id
      )
    SQL
  end
end

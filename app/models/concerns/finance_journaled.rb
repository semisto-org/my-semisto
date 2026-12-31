# Administratio — une pièce comptable JOURNALISÉE (audit comptable 2026-10-20,
# priorité 1 « inaltérabilité »). Inclus par `Expense`, `Revenue` et
# `Transaction`.
#
# Chaque geste laisse sa ligne au journal (`FinanceAuditEvent`), DANS la
# transaction du geste, quel que soit le chemin (écran, API, import, job) :
#   • création, modification (champ par champ, avant → après, lignes multi-taux
#     comprises), ajout et retrait d'un justificatif ;
#   • suppression, avec la pièce entière et son motif.
#
# La suppression est ENCADRÉE :
#   • une pièce rapprochée d'un mouvement ne se supprime pas (défaire d'abord le
#     rapprochement : c'est lui qui prouve que l'argent a bougé) ;
#   • une pièce qui l'exige (`deletion_reason_required?`) demande un motif ;
#   • ses justificatifs ne sont PAS effacés : ils sont détachés et restent
#     lisibles depuis le journal (conservation légale des pièces justificatives).
# La suppression du hub entier (cascade) n'est pas un geste comptable : ni garde
# ni ligne.
module FinanceJournaled
  extend ActiveSupport::Concern

  included do
    # Motif de suppression (exigé selon la pièce) et nom d'un acteur sans compte
    # (un formateur sur son lien My Semisto) — posés par l'appelant avant le geste.
    attr_accessor :deletion_reason, :journal_actor_name

    # En TÊTE des before_destroy : avant que les lignes et ventilations ne partent
    # avec leurs `dependent: :destroy`, et avant tout effet si la garde refuse.
    before_destroy :prepare_journaled_deletion, prepend: true
    after_create { journal!("created", changeset: journal_changeset(only_present: true)) }
    after_update do
      changes = journal_changeset
      journal!("updated", changeset: changes) if changes.any?
    end
    after_destroy { journal!("deleted", snapshot: journal_snapshot, reason: deletion_reason) unless destroyed_by_association }
  end

  def journal_events = FinanceAuditEvent.for_record(self).chronological

  # Retirer UN justificatif : il quitte la pièce, le fichier reste conservé et
  # lisible depuis le journal.
  def remove_document!(attachment_id)
    attachment = documents.attachments.find(attachment_id)
    self.class.transaction do
      journal!("document_removed", changeset: { "documents" => [ journal_document(attachment), nil ] })
      attachment.delete
      touch
    end
    documents.reset
    attachment
  end

  # Appelé par le crochet sur `ActiveStorage::Attachment` (initializer) à chaque
  # justificatif ajouté, quel que soit le chemin.
  def journal_document_added!(attachment)
    journal!("document_added", changeset: { "documents" => [ nil, journal_document(attachment) ] })
  end

  # À fournir par l'inclusion : `deletion_reason_required?`, `journal_reconciled?`
  # (et `journal_hub_id`/`journal_structure_id` si la pièce ne porte pas ses
  # colonnes `hub_id`/`structure_id`).
  def journal_locked? = false
  def journal_hub_id = hub_id
  def journal_structure_id = structure_id

  private

  def journal!(action, **attrs)
    FinanceAuditEvent.record!(self, action, actor_name: journal_actor_name, **attrs)
  end

  # À la création, la pièce entière (ses champs renseignés, valeurs par défaut
  # comprises) ; ensuite, seulement ce qui a changé.
  def journal_changeset(only_present: false)
    changes = if only_present
      FinanceAuditEvent.changeset_from(attributes.transform_values { |v| [ nil, v ] })
        .reject { |_k, (_before, after)| after.blank? && after != false }
    else
      FinanceAuditEvent.changeset_from(saved_changes)
    end
    changes.merge(journal_extra_changes)
  end

  # Les sous-lignes qui comptent (lignes multi-taux) : à surcharger.
  def journal_extra_changes = {}

  def journal_snapshot
    attributes.except("created_at", "updated_at")
      .transform_values { |v| FinanceAuditEvent.serialize_value(v) }
      .merge(@journal_deleted_parts || {})
  end

  # Les sous-lignes à garder dans l'instantané d'une suppression : à surcharger.
  def journal_parts = {}

  def journal_document(attachment)
    blob = attachment.blob
    { "attachment_id" => attachment.id, "blob_id" => blob&.id, "filename" => blob&.filename.to_s,
      "content_type" => blob&.content_type, "byte_size" => blob&.byte_size }
  end

  def prepare_journaled_deletion
    return if destroyed_by_association
    if journal_locked?
      errors.add(:base, :follows_its_piece)
      throw :abort
    end
    if journal_reconciled?
      errors.add(:base, :reconciled_cannot_be_deleted)
      throw :abort
    end
    if deletion_reason_required? && deletion_reason.to_s.strip.blank?
      errors.add(:base, :deletion_reason_required)
      throw :abort
    end
    @journal_deleted_parts = journal_parts
    keep_documents_on_deletion
  end

  # Les justificatifs survivent à la pièce : détachés SANS purge (le blob reste),
  # recensés dans l'instantané du journal.
  def keep_documents_on_deletion
    return unless respond_to?(:documents_attachments)
    kept = documents_attachments.to_a
    @journal_deleted_parts["documents"] = kept.map { |a| journal_document(a) }
    ActiveStorage::Attachment.where(id: kept.map(&:id)).delete_all
    documents_attachments.reset
  end
end

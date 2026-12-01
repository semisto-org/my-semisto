# Administratio — lecture du JOURNAL DES PIÈCES (audit comptable 2026-10-20,
# priorité 1) : rend une ligne de `FinanceAuditEvent` en français — qui, quand,
# par quel chemin, et ce qui a changé, champ par champ.
module FinanceJournalHelper
  # Champs qu'on ne montre pas : identifiants techniques et miroirs dérivés.
  HIDDEN_FIELDS = %w[structure_id cash_transaction_id cash_account_id reconciled_document_type
                     supplier_contact_id contact_id beneficiary_contact_id requested_by_id
                     experience_trainer_id pole_id project_id shop_sale_id piece_year].freeze

  def journal_action_label(event) = t("finance_audit.actions.#{event.action}")
  def journal_source_label(event) = t("finance_audit.sources.#{event.source}")

  def journal_actor(event)
    event.actor_name.presence || t("finance_audit.system_actor")
  end

  # [[libellé, avant, après]] — les changements lisibles d'une ligne, sans le bruit.
  # Dans l'ordre du lexique (objet, tiers, montants HT → TVA → TTC, dates…),
  # pas dans celui où la base les a rendus.
  def journal_changes(event)
    order = I18n.t("finance_audit.fields").keys.map(&:to_s)
    (event.changeset || {}).sort_by { |field, _| order.index(field) || order.size }.filter_map do |field, (before, after)|
      next if HIDDEN_FIELDS.include?(field)
      [ journal_field_label(field), journal_value(field, before), journal_value(field, after) ]
    end
  end

  def journal_field_label(field)
    t("finance_audit.fields.#{field}", default: field.to_s.humanize)
  end

  def journal_value(field, value)
    return "—" if value.nil? || value == ""
    return t(value ? "finance_audit.bool_yes" : "finance_audit.bool_no") if value == true || value == false
    case field
    when "piece_number" then value.to_s
    when "documents" then value.is_a?(Hash) ? value["filename"].to_s : value.to_s
    when "lines" then Array(value).map { |l| "#{l["label"].presence || "—"} #{eur_cents(l["amount_excl_vat_cents"].to_i)} (#{vat_rate_label(l["vat_rate"])})" }.join(" · ").presence || "—"
    when "reconciled_document_id" then "##{value}"
    when /_cents\z/ then eur_cents(value.to_i)
    when "status" then t("finance_audit.statuses.#{value}", default: value.to_s)
    when "expense_id" then "##{value}"
    when "kilometers"
      ActiveSupport::NumberHelper.number_to_rounded(value.to_d, precision: 1, strip_insignificant_zeros: true, separator: ",", delimiter: " ")
    when /date\z|_at\z|_on\z|\Adate\z/
      (Date.iso8601(value.to_s[0, 10]).strftime("%d/%m/%Y") rescue value.to_s)
    else value.to_s
    end
  end

  # Les justificatifs d'une pièce supprimée ou retirée restent lisibles : le blob
  # est conservé, on le retrouve par son id.
  def journal_documents(event)
    docs = event.action == "deleted" ? Array(event.snapshot&.dig("documents")) : Array(event.changeset&.dig("documents")).compact
    docs.filter_map do |doc|
      blob = doc["blob_id"] && ActiveStorage::Blob.find_by(id: doc["blob_id"])
      [ doc["filename"].presence || "—", blob ]
    end
  end
end

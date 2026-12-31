# v2 : le journal d'une pièce (dépense, recette), tel que le tiroir le montre
# (v1 `administratio/_record_journal`) : l'action, quand, qui, par quel chemin,
# ce qui a changé, le motif et les justificatifs (même lecture que
# `FinanceJournalHelper`). Le tiret long de la v1 devient un tiret court.
module Administratio::RecordJournal
  PATHS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers

  module_function

  def rows(record)
    record.journal_events.to_a.map do |ev|
      changes = ev.action == "created" ? [] : H.journal_changes(ev).reject { |label, _a, _b| label == H.journal_field_label("documents") }
      {
        id: ev.id,
        action: ev.action,
        label: H.journal_action_label(ev),
        at_time: ev.created_at.iso8601,
        who: H.journal_actor(ev),
        source: H.journal_source_label(ev),
        changes: changes.map { |label, before, after| { field: short(label), before: short(before), after: short(after) } },
        reason: ev.reason.presence,
        documents: H.journal_documents(ev).map do |name, blob|
          { name: short(name), url: blob && PATHS.rails_blob_path(blob, disposition: "inline", only_path: true) }
        end
      }
    end
  end

  def short(text) = text.to_s.tr("\u2014", "–")
end

# v2 : le journal d'une pièce (dépense, recette), tel que le tiroir le montre
# (v1 `administratio/_piece_journal`) : l'action, quand, qui, par quel chemin,
# ce qui a changé, le motif et les justificatifs (même lecture que
# `FinanceJournalHelper`). Le tiret long de la v1 devient un tiret court.
module Administratio::JournalDePiece
  CHEMINS = Rails.application.routes.url_helpers
  H = ApplicationController.helpers

  module_function

  def lignes(piece)
    piece.journal_events.to_a.map do |ev|
      changements = ev.action == "created" ? [] : H.journal_changes(ev).reject { |libelle, _a, _b| libelle == H.journal_field_label("documents") }
      {
        id: ev.id,
        action: ev.action,
        libelle: H.journal_action_label(ev),
        quand: ev.created_at.iso8601,
        qui: H.journal_actor(ev),
        source: H.journal_source_label(ev),
        changements: changements.map { |libelle, avant, apres| { champ: court(libelle), avant: court(avant), apres: court(apres) } },
        motif: ev.reason.presence,
        documents: H.journal_documents(ev).map do |nom, blob|
          { nom: court(nom), url: blob && CHEMINS.rails_blob_path(blob, disposition: "inline", only_path: true) }
        end
      }
    end
  end

  def court(texte) = texte.to_s.tr("\u2014", "–")
end

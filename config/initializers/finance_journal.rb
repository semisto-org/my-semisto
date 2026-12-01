# Audit comptable 2026-10-20 (priorité 1) — tout justificatif AJOUTÉ à une pièce
# journalisée (dépense, recette) laisse sa ligne au journal des pièces, quel que
# soit le chemin : formulaire, API, import Billit, script. Le retrait, lui, passe
# par `FinanceJournaled#remove_document!` (ActiveStorage retire par `delete`,
# sans rappel où se brancher).
ActiveSupport.on_load(:active_storage_attachment) do
  after_create do
    piece = record
    piece.journal_document_added!(self) if name == "documents" && piece.is_a?(FinanceJournaled)
  end
end

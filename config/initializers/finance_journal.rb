# Audit comptable 2026-10-20 (priorité 1) — tout justificatif AJOUTÉ à une pièce
# journalisée (dépense, recette) laisse sa ligne au journal des pièces, quel que
# soit le chemin : formulaire, API, import Billit, script. Le retrait, lui, passe
# par `FinanceJournaled#remove_document!` (ActiveStorage retire par `delete`,
# sans rappel où se brancher).
ActiveSupport.on_load(:active_storage_attachment) do
  after_create do
    the_record = record
    the_record.journal_document_added!(self) if name == "documents" && the_record.is_a?(FinanceJournaled)
  end
end

# Un justificatif réservé par l'API (`ApiDirectUpload`) qui a servi une fois n'est plus
# « jamais rattaché » : détaché d'une dépense (`remove_document!`, suppression de la pièce),
# il est gardé et relu par le journal. Le marqueur le dit au nettoyage.
ActiveSupport.on_load(:active_storage_attachment) do
  after_create { ApiDirectUpload.stamp_attached!(blob) }
end

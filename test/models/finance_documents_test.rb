require "test_helper"

# #389 — plusieurs justificatifs par pièce comptable, et la façade de compat
# `document` (singulier) sur laquelle s'appuient l'API, les serializers et les
# imports externes.
class FinanceDocumentsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @expense = @hub.expenses.create!(name: "Facture fournisseur", amount_excl_vat_euros: "100",
                                     vat_rate: "21", status: "paid")
    @revenue = @hub.revenues.create!(name: "Formation", amount_excl_vat_euros: "100",
                                     vat_rate: "6", status: "received")
  end

  def attach(record, name, content = "x")
    record.documents.attach(io: StringIO.new(content), filename: name, content_type: "application/pdf")
  end

  # Ce test dit la MULTIPLICITÉ, pas l'ordre : il compare sans ordre (l'ordre a
  # ses propres tests, plus bas).
  test "une dépense porte plusieurs justificatifs" do
    attach(@expense, "facture.pdf")
    attach(@expense, "preuve-paiement.pdf")
    assert_equal %w[facture.pdf preuve-paiement.pdf],
                 @expense.reload.documents.attachments.map { |a| a.filename.to_s }.sort
  end

  # ── Ordre des justificatifs (#1131) ────────────────────────────────────────
  # L'ordre COMPTE pour l'utilisateur : l'écran d'édition numérote les pièces
  # (« Pièce 1 », « Pièce 2 ») et prévisualise la première, la liste des dépenses
  # ouvre la première d'un clic, et la façade `document` (API, serializers,
  # imports) rend la première. Cet ordre est l'ORDRE D'AJOUT, et il est garanti
  # par l'application (`order(:id)` sur `documents_attachments`), pas par le
  # hasard du retour de PostgreSQL. Les trois tests suivants testent ce garant.
  test "l'ordre des justificatifs est imposé par l'application, pas par la base" do
    assert_match(/ORDER BY .*"active_storage_attachments"\."id" ASC/,
                 @expense.documents_attachments.to_sql)
    assert_match(/ORDER BY .*"active_storage_attachments"\."id" ASC/,
                 @revenue.documents_attachments.to_sql)
  end

  test "les justificatifs se lisent dans l'ordre d'ajout" do
    attach(@expense, "facture.pdf")
    attach(@expense, "preuve-paiement.pdf")
    attach(@expense, "avoir.pdf")
    assert_equal %w[facture.pdf preuve-paiement.pdf avoir.pdf],
                 @expense.reload.documents.attachments.map { |a| a.filename.to_s }
    # Le garant est l'id de l'attachment : c'est bien lui qui trie, pas le nom.
    ids = @expense.documents.attachments.map(&:id)
    assert_equal ids.sort, ids
  end

  test "une pièce retirée puis rejointe repasse en dernier" do
    attach(@expense, "facture.pdf")
    attach(@expense, "preuve-paiement.pdf")
    @expense.reload.documents.attachments.find { |a| a.filename.to_s == "facture.pdf" }.purge
    attach(@expense.reload, "facture.pdf")
    assert_equal %w[preuve-paiement.pdf facture.pdf],
                 @expense.reload.documents.attachments.map { |a| a.filename.to_s }
    assert_equal "preuve-paiement.pdf", @expense.document.filename.to_s
  end

  test "une recette porte plusieurs pièces jointes" do
    attach(@revenue, "facture.pdf")
    attach(@revenue, "avoir.pdf")
    assert_equal 2, @revenue.reload.documents.attachments.size
  end

  test "retirer une pièce laisse les autres en place" do
    attach(@expense, "a.pdf")
    attach(@expense, "b.pdf")
    @expense.reload.documents.attachments.find { |a| a.filename.to_s == "a.pdf" }.purge
    assert_equal [ "b.pdf" ], @expense.reload.documents.attachments.map { |a| a.filename.to_s }
  end

  # ── Façade de compat `document` (singulier) ────────────────────────────────
  test "document.attached? suit la collection" do
    assert_not @expense.document.attached?
    attach(@expense, "facture.pdf")
    assert @expense.reload.document.attached?
  end

  test "document renvoie la PREMIÈRE pièce et délègue ses méthodes" do
    attach(@expense, "facture.pdf")
    attach(@expense, "seconde.pdf")
    @expense.reload
    assert_equal "facture.pdf", @expense.document.filename.to_s
    assert_equal "application/pdf", @expense.document.content_type
    assert_not @expense.document.image?
  end

  test "document.attach ajoute à la collection (compat imports externes)" do
    @expense.document.attach(io: StringIO.new("x"), filename: "via-compat.pdf")
    @expense.document.attach(io: StringIO.new("y"), filename: "seconde.pdf")
    assert_equal 2, @expense.reload.documents.attachments.size
  end

  test "record.document = fichier ajoute une pièce" do
    @expense.document = { io: StringIO.new("x"), filename: "via-writer.pdf", content_type: "application/pdf" }
    assert @expense.reload.documents.attached?
  end

  test "document sans pièce est nil-safe sur attached?" do
    assert_not @expense.document.attached?
    assert_nil @expense.document.blob
    assert_nil @expense.document.to_model
  end

  test "le contrôle TVA « sans justificatif » compte zéro pièce" do
    # Une dépense avec au moins une pièce ne doit pas être signalée.
    attach(@expense, "facture.pdf")
    without_record = @hub.expenses.create!(name: "Sans pièce", amount_excl_vat_euros: "50",
                                       vat_rate: "21", status: "paid")
    missing = [ @expense, without_record ].reject { |e| e.reload.documents.attached? }
    assert_equal [ without_record ], missing
  end
end

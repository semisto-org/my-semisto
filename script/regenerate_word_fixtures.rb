# ISC-1051 (#1162) — REFABRIQUER LES FIXTURES D'IMPORT WORD.
#
#   bin/rails runner script/regenerate_word_fixtures.rb
#
# Les `.docx` du banc sont des BINAIRES commités : sans ce script, personne ne
# saurait plus d'où ils viennent ni comment les refaire après un changement de
# la table de correspondance. Il en fabrique deux familles, et réécrit les HTML
# attendus depuis le convertisseur — à relire en diff, jamais à croire sur
# parole.
#
#   • `notes-reunion.docx` et `notes-brutes.docx` — par `textutil -convert docx`
#     (macOS uniquement). Mesure du 2026-09-09 : le convertisseur d'Apple
#     n'écrit NI `w:pStyle`, NI `w:numPr`, NI `w:hyperlink` — il exprime les
#     titres par une taille de police, les listes par une puce littérale et les
#     liens par du texte souligné. Ces fichiers prouvent donc la couche des
#     RUNS et la lecture d'un .docx écrit par un TIERS, pas la structure.
#   • `notes-reunion-word.docx` — les FORMES que Word écrit (styles de titre,
#     numbering.xml, rels de lien, tableau, image, révisions), assemblées par
#     `WordImportTestHelper`. C'est ce fichier que le banc système importe.
require Rails.root.join("test/test_helpers/word_import_test_helper")

include WordImportTestHelper # rubocop:disable Style/MixinUsage -- script one-shot

FIXTURES = Rails.root.join("test/fixtures/files")

# ── 1. Les deux .docx de textutil, depuis leurs HTML de référence ────────────
if RUBY_PLATFORM.include?("darwin") && File.executable?("/usr/bin/textutil")
  %w[notes-reunion notes-brutes].each do |nom|
    source = FIXTURES.join("#{nom}.html")
    system("/usr/bin/textutil", "-convert", "docx", "-inputencoding", "UTF-8",
           source.to_s, "-output", FIXTURES.join("#{nom}.docx").to_s, exception: true)
    puts "[textutil] #{nom}.docx"
  end
else
  puts "[textutil] absent (hors macOS) — les .docx de textutil sont laissés tels quels"
end

# ── 2. Le .docx « aux formes de Word » ───────────────────────────────────────
corps = +""
corps << w_p(w_run("Réunion du 8 septembre"), style: "Titre1")
corps << w_p(w_run("Présents : Maëlle, ") + w_run("François", "b") + w_run(" et Mohammad."))
corps << w_p(w_run("Irrigation de la parcelle sud"), style: "Heading2")
corps << w_p(w_run("Le devis est ") + w_run("arrivé", "b") + w_run(" et il est ") + w_run("correct", "i") +
             w_run(" — « 1 900 € posé », ") + w_run("hors pose", "strike") + w_run(" comprise."))
corps << w_p(w_run("Relancer la coopérative"), num: 1, ilvl: 0)
corps << w_p(w_run("demander le délai de livraison"), num: 1, ilvl: 1)
corps << w_p(w_run("Comparer les prix avant de signer"), num: 1, ilvl: 0)
corps << w_p(w_run("Décisions"), style: "Heading3")
corps << w_p(w_run("On signe chez eux"), num: 2, ilvl: 0)
corps << w_p(w_run("On plante en novembre"), num: 2, ilvl: 0)
corps << w_p(w_run("Le devis est en ligne : ") + %(<w:hyperlink r:id="rId7">#{w_run("cooperative-ciney.be")}</w:hyperlink>))
corps << w_p(w_run("« Mieux vaut planter tôt que planter beaucoup. »"), style: "Quote")
corps << "<w:tbl><w:tr><w:tc>#{w_p(w_run('Poste'))}</w:tc><w:tc>#{w_p(w_run('Prix'))}</w:tc></w:tr>" \
         "<w:tr><w:tc>#{w_p(w_run('Bâche'))}</w:tc><w:tc>#{w_p(w_run('1 900 €'))}</w:tc></w:tr></w:tbl>"
corps << w_p(%(<w:r><w:drawing/></w:r>) + w_run("Plan de la parcelle (photo)"))
corps << w_p("")
corps << w_p("")
corps << w_p(%(<w:ins>#{w_run("Ajouté après relecture.")}</w:ins><w:del><w:r><w:delText>Phrase supprimée.</w:delText></w:r></w:del>))
corps << w_p(w_run("Fin de séance.") + %(<w:r><w:br/><w:t xml:space="preserve">Prochaine le 6 octobre.</w:t></w:r>))

octets = build_docx(corps,
  numbering: w_numbering("1" => %w[bullet bullet], "2" => %w[decimal]),
  styles: w_styles("Titre1" => "heading 1", "Heading2" => "heading 2",
                   "Heading3" => "heading 3", "Quote" => "Quote"),
  rels: w_rels("rId7" => "https://cooperative-ciney.be/devis"))
FIXTURES.join("notes-reunion-word.docx").binwrite(octets)
puts "[helper] notes-reunion-word.docx"

# ── 3. Les HTML attendus, relus depuis le convertisseur ──────────────────────
{ "notes-reunion" => FIXTURES.join("notes-reunion.docx"),
  "notes-reunion-word" => FIXTURES.join("notes-reunion-word.docx") }.each do |nom, chemin|
  FIXTURES.join("#{nom}.expected.html").write(WordImport.new(chemin.binread).to_html)
  puts "[attendu] #{nom}.expected.html"
end

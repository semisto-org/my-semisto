require "test_helper"

# ISC-1046/1051 (#1162) — LE CONVERTISSEUR .docx → HTML LEXXY, RÈGLE PAR RÈGLE.
#
# Un test par ligne de la table de correspondance écrite en tête de
# `app/lib/word_import.rb`, chacun sur un `.docx` MINIMAL construit à la volée
# (helper rubyzip : du vrai OOXML, pas une chaîne HTML déguisée). Puis deux
# fichiers DORÉS commités, comparés à la balise près :
#
#   • `notes-reunion.docx` — produit par `textutil -convert docx` (macOS) depuis
#     `notes-reunion.html`. C'est un .docx écrit par un TIERS, qu'on lit de bout
#     en bout. Mesure du 2026-09-09 : le convertisseur d'Apple n'écrit NI
#     `w:pStyle`, NI `w:numPr`, NI `w:hyperlink` — il exprime les titres par une
#     taille de police, les listes par une puce littérale et les liens par du
#     texte bleu souligné. Ce doré prouve donc la couche des RUNS (gras,
#     italique, barré, accents, guillemets typographiques, ordre) ; il ne peut
#     rien prouver de la structure.
#   • `notes-reunion-word.docx` — les FORMES que Word écrit (styles de titre,
#     numbering.xml, rels de lien, tableau, image, révisions), construites par
#     le helper puis commitées. C'est ce doré-là qui tient la structure, et
#     c'est lui que le banc système importe.
class WordImportTest < ActiveSupport::TestCase
  include WordImportTestHelper

  def convert_names(body, **parts) = WordImport.new(build_docx(body, **parts))

  def html(body, **parts) = convert_names(body, **parts).to_html

  # ── Blocs ──────────────────────────────────────────────────────────────────

  test "un paragraphe devient un p" do
    assert_equal "<p>Parcelle sud.</p>", html(w_p(w_run("Parcelle sud.")))
  end

  test "les styles de titre prennent les balises que Lexxy pose (h2/h3/h4)" do
    body = w_p(w_run("Le titre"), style: "Title") +
            w_p(w_run("Un"), style: "Heading1") +
            w_p(w_run("Deux"), style: "Heading2") +
            w_p(w_run("Trois"), style: "Heading3") +
            w_p(w_run("Quatre"), style: "Heading4")
    styles = w_styles("Title" => "Title", "Heading1" => "heading 1", "Heading2" => "heading 2",
                      "Heading3" => "heading 3", "Heading4" => "heading 4")
    assert_equal "<h2>Le titre</h2><h2>Un</h2><h3>Deux</h3><h4>Trois</h4><h4>Quatre</h4>",
                 html(body, styles: styles)
  end

  test "un style de titre FRANÇAIS est reconnu par son identifiant localisé" do
    # Word garde le nom anglais du style intégré, mais l'identifiant est
    # localisé — et certains documents n'embarquent même pas styles.xml.
    assert_equal "<h2>Réunion</h2>", html(w_p(w_run("Réunion"), style: "Titre1"))
    assert_equal "<h3>Sujet</h3>", html(w_p(w_run("Sujet"), style: "Titre 2"))
  end

  test "un style de citation devient un blockquote" do
    body = w_p(w_run("On plante."), style: "Quote") + w_p(w_run("On arrose."), style: "IntenseQuote")
    assert_equal "<blockquote>On plante.</blockquote><blockquote>On arrose.</blockquote>", html(body)
  end

  # ── Habits de texte ────────────────────────────────────────────────────────

  test "gras, italique et barré sortent en strong, em et del" do
    body = w_p(w_run("un ") + w_run("gras", "b") + w_run(" un ") + w_run("italique", "i") +
                w_run(" un ") + w_run("barré", "strike") + w_run(" un ") + w_run("double", "dstrike"))
    assert_equal "<p>un <strong>gras</strong> un <em>italique</em> un <del>barré</del> un <del>double</del></p>",
                 html(body)
  end

  test "le souligné et le surlignage sont abandonnés — le texte reste" do
    body = w_p(w_run("souligné", "u") + w_run(" et ") + w_run("surligné", "highlight"))
    assert_equal "<p>souligné et surligné</p>", html(body)
  end

  test "les runs adjacents de même habit fusionnent" do
    # Word découpe volontiers une phrase en cinq runs identiques : cinq
    # <strong> collés ne ressemblent pas à ce que Lexxy écrit.
    body = w_p(w_run("Par", "b") + w_run("celle", "b") + w_run(" sud"))
    assert_equal "<p><strong>Parcelle</strong> sud</p>", html(body)
  end

  test "une espace seule entre deux runs n'est pas avalée" do
    body = w_p(w_run("gras", "b") + w_run(" ") + w_run("italique", "i"))
    assert_equal "<p><strong>gras</strong> <em>italique</em></p>", html(body)
  end

  test "w:br devient un br, la tabulation une espace, xml:space preserve est respecté" do
    body = "<w:p><w:r><w:t xml:space=\"preserve\">avant </w:t><w:br/><w:t>après</w:t><w:tab/><w:t>tabulé</w:t></w:r></w:p>"
    assert_equal "<p>avant <br>après tabulé</p>", html(body)
  end

  test "un w:val désactivant ne met pas le texte en gras" do
    body = "<w:p><w:r><w:rPr><w:b w:val=\"0\"/></w:rPr><w:t>ordinaire</w:t></w:r></w:p>"
    assert_equal "<p>ordinaire</p>", html(body)
  end

  # ── Liens ──────────────────────────────────────────────────────────────────

  test "un hyperlink r:id devient un a href résolu par les rels" do
    body = w_p(%(<w:hyperlink r:id="rId9">#{w_run("le devis")}</w:hyperlink>))
    assert_equal %(<p><a href="https://semisto.org/devis">le devis</a></p>),
                 html(body, rels: w_rels("rId9" => "https://semisto.org/devis"))
  end

  test "une ancre interne au document reste du texte simple" do
    body = w_p(%(<w:hyperlink w:anchor="_Toc12">#{w_run("voir plus haut")}</w:hyperlink>))
    assert_equal "<p>voir plus haut</p>", html(body)
  end

  test "un lien vers autre chose que http ou mailto reste du texte simple" do
    body = w_p(%(<w:hyperlink r:id="rId9">#{w_run("un fichier")}</w:hyperlink>))
    assert_equal "<p>un fichier</p>", html(body, rels: w_rels("rId9" => "file:///Users/maëlle/secret.txt"))
  end

  # ── Listes ─────────────────────────────────────────────────────────────────

  test "une liste à puces devient un ul, une liste numérotée un ol" do
    body = w_p(w_run("un"), num: 1) + w_p(w_run("deux"), num: 1) + w_p(w_run("premier"), num: 2)
    output = html(body, numbering: w_numbering("1" => %w[bullet], "2" => %w[decimal]))
    assert_equal "<ul><li>un</li><li>deux</li></ul><ol><li>premier</li></ol>", output.gsub("\n", "")
  end

  test "les items s'imbriquent selon w:ilvl" do
    body = w_p(w_run("racine"), num: 1, ilvl: 0) +
            w_p(w_run("enfant"), num: 1, ilvl: 1) +
            w_p(w_run("petit-enfant"), num: 1, ilvl: 2) +
            w_p(w_run("racine 2"), num: 1, ilvl: 0)
    output = html(body, numbering: w_numbering("1" => %w[bullet bullet bullet])).gsub("\n", "")
    assert_equal "<ul><li>racine<ul><li>enfant<ul><li>petit-enfant</li></ul></li></ul></li><li>racine 2</li></ul>", output
  end

  test "des listes adjacentes de même nature fusionnent, un changement de nature en ouvre une autre" do
    body = w_p(w_run("a"), num: 1) + w_p(w_run("b"), num: 1) +
            w_p(w_run("1"), num: 2) + w_p(w_run("2"), num: 2)
    output = html(body, numbering: w_numbering("1" => %w[bullet], "2" => %w[lowerLetter])).gsub("\n", "")
    assert_equal "<ul><li>a</li><li>b</li></ul><ol><li>1</li><li>2</li></ol>", output
  end

  test "sans numbering.xml une liste retombe sur la puce plutôt que d'échouer" do
    assert_equal "<ul><li>un</li></ul>", html(w_p(w_run("un"), num: 1)).gsub("\n", "")
  end

  # ── Tableaux, images, révisions ────────────────────────────────────────────

  test "un tableau est aplati — une ligne, un p, cellules jointes par un point médian" do
    body = "<w:tbl><w:tr><w:tc>#{w_p(w_run('Poste'))}</w:tc><w:tc>#{w_p(w_run('Prix'))}</w:tc></w:tr>" \
            "<w:tr><w:tc>#{w_p(w_run('Bâche'))}</w:tc><w:tc>#{w_p(w_run('1 900 €'))}</w:tc></w:tr></w:tbl>"
    assert_equal "<p>Poste · Prix</p><p>Bâche · 1 900 €</p>", html(body)
  end

  test "les images sont ignorées, comptées, et le texte autour reste" do
    body = w_p(%(<w:r><w:drawing/></w:r>) + w_run("la légende")) +
            w_p(%(<w:r><w:pict/></w:r>) + w_run("une autre"))
    document = convert_names(body)
    assert_equal "<p>la légende</p><p>une autre</p>", document.to_html
    assert_equal [ { key: "images_ignored", count: 2 } ], document.warnings
  end

  test "w:ins entre, w:del sort" do
    body = w_p(%(<w:ins>#{w_run("gardé")}</w:ins><w:del><w:r><w:delText>jeté</w:delText></w:r></w:del>))
    assert_equal "<p>gardé</p>", html(body)
  end

  # ── Blancs, encodage, sûreté ───────────────────────────────────────────────

  test "les paragraphes vides consécutifs sont réduits à un seul, ceux des bords tombent" do
    body = w_p("") + w_p(w_run("un")) + w_p("") + w_p("") + w_p("") + w_p(w_run("deux")) + w_p("")
    assert_equal "<p>un</p><p></p><p>deux</p>", html(body)
  end

  test "l'UTF-8 et les guillemets typographiques traversent intacts" do
    body = w_p(w_run("« Où l'on plante — à 1 900 €, ça passe. »"))
    assert_includes html(body), "« Où l'on plante — à 1 900 €, ça passe. »"
  end

  test "le HTML est déjà sanitisé : un second passage ne change rien" do
    body = w_p(w_run("Réunion"), style: "Titre1") + w_p(w_run("gras", "b")) +
            w_p(w_run("un"), num: 1) + w_p(w_run("cité"), style: "Quote")
    output = html(body, numbering: w_numbering("1" => %w[bullet]))
    assert_equal output, WordImport.sanitize_html(output)
  end

  test "une injection dans le texte d'un run sort échappée, jamais en balise" do
    body = w_p(w_run("<script>alert(1)</script>")) +
            w_p(%(<w:hyperlink r:id="rId1">#{w_run('clique')}</w:hyperlink>))
    output = html(body, rels: w_rels("rId1" => "javascript:alert(1)"))
    assert_not_includes output, "<script"
    assert_not_includes output, "javascript:"
    assert_includes output, "&lt;script&gt;"
  end

  # ── Refus nommés ───────────────────────────────────────────────────────────

  test "ce qui n'est pas un zip est illisible" do
    assert_raises(WordImport::Unreadable) { WordImport.new("ceci n'est pas une archive") }
  end

  test "un zip sans word/document.xml est illisible" do
    bytes = zipper("[Content_Types].xml" => CONTENT_TYPES, "_rels/.rels" => PACKAGE_RELS)
    assert_raises(WordImport::Unreadable) { WordImport.new(bytes) }
  end

  test "un XML cassé est illisible — jamais un arbre inventé" do
    broken = %(<?xml version="1.0"?><w:document #{WordImportTestHelper::W}><w:body><w:p><w:r>)
    assert_raises(WordImport::Unreadable) { WordImport.new(build_docx(nil, document: broken)) }
  end

  test "un document sans un mot est vide" do
    assert_raises(WordImport::EmptyDocument) { WordImport.new(build_docx(w_p("") + w_p(""))) }
  end

  test "un document qui ne porte QU'une image est vide lui aussi" do
    assert_raises(WordImport::EmptyDocument) { WordImport.new(build_docx(w_p("<w:r><w:drawing/></w:r>"))) }
  end

  test "une entrée qui se décompresse au-delà de la borne est refusée (bombe zip)" do
    inflated = "<w:t>#{'a' * (WordImport::MAX_UNZIPPED + 10)}</w:t>"
    bytes = build_docx(nil, document: %(<?xml version="1.0"?><w:document #{WordImportTestHelper::W}><w:body><w:p><w:r>#{inflated}</w:r></w:p></w:body></w:document>))
    assert_raises(WordImport::Unreadable) { WordImport.new(bytes) }
  end

  # ── La porte des contrôleurs : lire! valide avant de lire ───────────────────

  def upload_file(path, type: WordImport::CONTENT_TYPE)
    Rack::Test::UploadedFile.new(Rails.root.join(path), type)
  end

  test "lire! refuse l'absence de fichier, le mauvais type et le trop-lourd" do
    assert_raises(WordImport::MissingFile) { WordImport.read!(nil) }
    assert_raises(WordImport::MissingFile) { WordImport.read!("") }
    assert_raises(WordImport::UnsupportedFile) { WordImport.read!(upload_file("test/fixtures/files/notes-reunion.html", type: "text/html")) }

    stub_singleton(WordImport, :size, ->(_file) { WordImport::MAX_BYTES + 1 }) do
      assert_raises(WordImport::TooLarge) { WordImport.read!(upload_file("test/fixtures/files/notes-reunion.docx")) }
    end
  end

  test "lire! accepte un .docx annoncé sans type précis, refuse un .doc" do
    assert WordImport.read!(upload_file("test/fixtures/files/notes-reunion.docx", type: "application/octet-stream"))
    doc97 = upload_file("test/fixtures/files/notes-reunion.docx", type: "application/msword")
    assert_raises(WordImport::UnsupportedFile) { WordImport.read!(doc97) }
  end

  # ── Ajouter à la suite ─────────────────────────────────────────────────────

  test "joindre rabote les blocs vides de la fin avant de coller" do
    assert_equal "<p>déjà</p><p>ajouté</p>", WordImport.attach("<p>déjà</p><p></p><p><br></p>", "<p>ajouté</p>")
    assert_equal "<p>ajouté</p>", WordImport.attach("<div><br></div>", "<p>ajouté</p>")
    assert_equal "<p>ajouté</p>", WordImport.attach(nil, "<p>ajouté</p>")
  end

  # ── Les fichiers dorés ─────────────────────────────────────────────────────

  test "le fichier doré de textutil rend EXACTEMENT le HTML attendu" do
    bytes = Rails.root.join("test/fixtures/files/notes-reunion.docx").binread
    expected = Rails.root.join("test/fixtures/files/notes-reunion.expected.html").read
    assert_equal expected, WordImport.new(bytes).to_html
  end

  test "le fichier doré aux formes de Word rend EXACTEMENT le HTML attendu" do
    bytes = Rails.root.join("test/fixtures/files/notes-reunion-word.docx").binread
    expected = Rails.root.join("test/fixtures/files/notes-reunion-word.expected.html").read
    document = WordImport.new(bytes)
    assert_equal expected, document.to_html
    assert_equal [ { key: "images_ignored", count: 1 } ], document.warnings
    # Ce qu'un lecteur veut y reconnaître, nommé plutôt que noyé dans la
    # comparaison : les titres aux crans de Lexxy, les listes imbriquées, le
    # lien, le tableau aplati — et AUCUN div d'emballage.
    assert_includes document.to_html, "<h2>Réunion du 8 septembre</h2>"
    assert_includes document.to_html, "<h4>Décisions</h4>"
    assert_includes document.to_html, "<ul><li>demander le délai de livraison</li></ul>"
    assert_includes document.to_html, %(<a href="https://cooperative-ciney.be/devis">)
    assert_includes document.to_html, "<p>Bâche · 1 900 €</p>"
    assert_not_includes document.to_html, "<div"
  end

  test "un second .docx de textutil traverse aussi — accents, guillemets, emphase" do
    bytes = Rails.root.join("test/fixtures/files/notes-brutes.docx").binread
    output = WordImport.new(bytes).to_html
    assert_includes output, "Pépinière — bilan d"
    assert_includes output, "« on double la surface d'ombrage l'an prochain »"
    assert_includes output, "<strong>Amelanchier</strong>"
    assert_includes output, "<em>fuite suspectée</em>"
    assert_not_includes output, "<div"
  end
end

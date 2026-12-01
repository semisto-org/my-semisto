# ISC-1051 (#1162) — FABRIQUER DE VRAIS `.docx` DANS LE BANC.
#
# Le convertisseur `WordImport` lit de l'OOXML : le tester sur des chaînes HTML
# ne prouverait rien. Ce helper écrit de VRAIES archives `.docx` en mémoire
# (rubyzip, les mêmes parts que Word pose : `[Content_Types].xml`, les rels du
# paquet, `word/document.xml`, et à la demande `numbering.xml`, `styles.xml`,
# `word/_rels/document.xml.rels`). Une règle de la table de correspondance = un
# document minimal = un test.
#
# Ce n'est PAS circulaire : le helper écrit du XML à la main, à la forme que
# Word écrit ; le convertisseur ne partage aucune ligne avec lui.
module WordImportTestHelper
  W = 'xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main"'.freeze
  R = 'xmlns:r="http://schemas.openxmlformats.org/officeDocument/2006/relationships"'.freeze

  CONTENT_TYPES = <<~XML.freeze
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Types xmlns="http://schemas.openxmlformats.org/package/2006/content-types">
      <Default Extension="rels" ContentType="application/vnd.openxmlformats-package.relationships+xml"/>
      <Default Extension="xml" ContentType="application/xml"/>
      <Override PartName="/word/document.xml" ContentType="application/vnd.openxmlformats-officedocument.wordprocessingml.document.main+xml"/>
    </Types>
  XML

  PACKAGE_RELS = <<~XML.freeze
    <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
    <Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">
      <Relationship Id="rId1" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/officeDocument" Target="word/document.xml"/>
    </Relationships>
  XML

  # Les octets d'un `.docx`. `corps` est le contenu de `<w:body>`.
  def build_docx(corps, numbering: nil, styles: nil, rels: nil, document: nil, parts: {})
    document ||= <<~XML
      <?xml version="1.0" encoding="UTF-8" standalone="yes"?>
      <w:document #{W} #{R}><w:body>#{corps}</w:body></w:document>
    XML

    entrees = { "[Content_Types].xml" => CONTENT_TYPES, "_rels/.rels" => PACKAGE_RELS,
                "word/document.xml" => document }
    entrees["word/numbering.xml"] = numbering if numbering
    entrees["word/styles.xml"] = styles if styles
    entrees["word/_rels/document.xml.rels"] = rels if rels
    entrees.merge!(parts)

    zipper(entrees)
  end

  def zipper(entrees)
    tampon = Zip::OutputStream.write_buffer(StringIO.new) do |zip|
      entrees.each do |nom, contenu|
        zip.put_next_entry(nom)
        zip.write(contenu)
      end
    end
    tampon.string
  end

  # ── Petits patrons OOXML, à la forme que Word écrit ───────────────────────

  # Un run : `texte` avec ses propriétés (`b`, `i`, `strike`, `dstrike`, `u`).
  def w_run(texte, *props)
    rpr = props.empty? ? "" : "<w:rPr>#{props.map { |p| "<w:#{p}/>" }.join}</w:rPr>"
    %(<w:r>#{rpr}<w:t xml:space="preserve">#{ERB::Util.html_escape(texte)}</w:t></w:r>)
  end

  # Un paragraphe : `style` pose `w:pStyle`, `num` pose `w:numPr`.
  def w_p(contenu, style: nil, num: nil, ilvl: 0)
    ppr = +""
    ppr << %(<w:pStyle w:val="#{style}"/>) if style
    ppr << %(<w:numPr><w:ilvl w:val="#{ilvl}"/><w:numId w:val="#{num}"/></w:numPr>) if num
    "<w:p>#{ppr.empty? ? '' : "<w:pPr>#{ppr}</w:pPr>"}#{contenu}</w:p>"
  end

  # `styles.xml` : styleId → nom intégré (Word garde le nom ANGLAIS même en
  # interface française, où l'identifiant est localisé).
  def w_styles(couples)
    corps = couples.map { |id, nom| %(<w:style w:styleId="#{id}"><w:name w:val="#{nom}"/></w:style>) }.join
    %(<?xml version="1.0" encoding="UTF-8"?><w:styles #{W}>#{corps}</w:styles>)
  end

  # `numbering.xml` : numId → format par niveau, via l'abstractNum comme Word.
  # `definitions` : { "1" => [ "bullet", "bullet" ], "2" => [ "decimal" ] }
  def w_numbering(definitions)
    abstraits = definitions.map do |num_id, formats|
      niveaux = formats.each_with_index.map { |fmt, i| %(<w:lvl w:ilvl="#{i}"><w:numFmt w:val="#{fmt}"/></w:lvl>) }.join
      %(<w:abstractNum w:abstractNumId="#{num_id}0">#{niveaux}</w:abstractNum>)
    end.join
    nums = definitions.keys.map { |num_id| %(<w:num w:numId="#{num_id}"><w:abstractNumId w:val="#{num_id}0"/></w:num>) }.join
    %(<?xml version="1.0" encoding="UTF-8"?><w:numbering #{W}>#{abstraits}#{nums}</w:numbering>)
  end

  # `word/_rels/document.xml.rels` : rId → cible externe (un lien).
  def w_rels(couples)
    corps = couples.map do |id, cible|
      %(<Relationship Id="#{id}" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/hyperlink" Target="#{cible}" TargetMode="External"/>)
    end.join
    %(<?xml version="1.0" encoding="UTF-8"?><Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships">#{corps}</Relationships>)
  end
end

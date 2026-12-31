# ISC-1046 (#1162) — LIRE UN .docx ET EN RENDRE DU HTML LEXXY.
#
# Certaines personnes prennent leurs notes de réunion dans Word. Copier-coller
# de Word vers Lexxy donne un HTML sale ; ce service fait le chemin propre :
# il ouvre le `.docx` (une archive zip), lit son OOXML et rend le HTML que
# Lexxy AURAIT produit si le même contenu avait été tapé à la main — pour qu'il
# se réédite ensuite sans surprise.
#
# ── AUCUN NOUVEL OUTIL ──────────────────────────────────────────────────────
# rubyzip + Nokogiri, tous deux déjà au bundle (patron `NovaFiles.docx_text`,
# qui n'est pas touché : il extrait du TEXTE pour Nova, ici on veut la MISE EN
# FORME). Pas de pandoc, pas de LibreOffice, rien de neuf dans l'image
# `ruby:slim`.
#
# ── SÉCURITÉ : un .docx est une archive fournie par l'utilisateur ───────────
#   • on ne DÉCOMPRESSE rien sur le disque — on lit trois entrées NOMMÉES en
#     mémoire (`word/document.xml`, `word/numbering.xml`, `word/styles.xml`,
#     `word/_rels/document.xml.rels`) ; aucun chemin ne vient de l'archive,
#     donc aucune traversée de répertoire possible ;
#   • la taille DÉCOMPRESSÉE de chaque entrée est bornée (`MAX_UNZIPPED`) avant
#     lecture — une bombe zip est refusée, pas avalée ;
#   • le XML est parsé en `strict` + `nonet` et SANS substitution d'entités
#     (`noent` reste éteint) : ni XXE, ni « milliard de rires », ni accès
#     réseau ;
#   • le HTML produit repasse par le SANITISEUR ActionText avant d'être écrit,
#     avec la MÊME liste que l'éditeur — rien n'entre dans la note qui ne
#     puisse en ressortir.
#
# ── TABLE DE CORRESPONDANCE (le contrat, à lire avant de toucher au code) ───
#
#   Word (OOXML)                          →  HTML Lexxy
#   ────────────────────────────────────────────────────────────────────────
#   w:p                                   →  <p>
#   style Title/Titre, Heading 1/Titre 1  →  <h2>   (titre GRAND)
#   style Heading 2/Titre 2               →  <h3>   (titre MOYEN)
#   style Heading 3..9/Titre 3..9         →  <h4>   (titre PETIT)
#   style Quote/Citation/Intense Quote    →  <blockquote>
#   w:numPr (+ numbering.xml)             →  <ul>/<ol> selon w:numFmt,
#                                            IMBRIQUÉES selon w:ilvl,
#                                            adjacentes fusionnées
#   w:b                                   →  <strong>
#   w:i                                   →  <em>
#   w:strike / w:dstrike                  →  <del>          (voir ci-dessous)
#   w:u, w:highlight                      →  ABANDONNÉS (le texte reste)
#   w:hyperlink r:id                      →  <a href> résolu par les rels
#   w:hyperlink w:anchor (ancre interne)  →  texte simple
#   w:br                                  →  <br>
#   w:tab                                 →  une espace
#   w:tbl                                 →  une ligne = un <p>, cellules
#                                            jointes par « · » (Lexxy n'a pas
#                                            de tableau ; rien n'est perdu)
#   w:drawing / w:pict / w:object         →  ignorés + avertissement
#                                            `images_ignored` (compté)
#   w:ins                                 →  accepté (le texte inséré entre)
#   w:del                                 →  ignoré (le texte supprimé sort)
#   commentaires, notes de bas de page,
#   en-têtes / pieds de page              →  ignorés (hors de w:body)
#   paragraphes vides consécutifs         →  réduits à un seul
#
# ── DEUX POINTS MESURÉS, PAS SUPPOSÉS (2026-09-09) ──────────────────────────
#
# 1. LES BALISES DE TITRE viennent de Lexxy, pas d'une convention. Lexxy 0.9.31
#    lie ses commandes `setFormatHeadingLarge/Medium/Small` à
#    `config.get("headings")[0|1|2]`, dont le défaut est
#    `[ "h2", "h3", "h4" ]` (lexxy.js l. 7627 et l. 12113) — et l'app ne le
#    redéfinit nulle part. Un titre importé porte donc EXACTEMENT la balise que
#    la barre d'outils pose.
#
# 2. LE BARRÉ SORT EN `<del>`, PAS EN `<s>`. La liste blanche effective du
#    sanitiseur ActionText (`Rails::HTML4::SafeListSanitizer.allowed_tags` +
#    figure/figcaption/action-text-attachment) NE CONTIENT NI `s` NI `strike`
#    NI `u` NI `table` : un `<s>` serait effacé au rendu et le barré perdu.
#    `del` y est, LUI — et Lexxy l'importe explicitement comme du barré
#    (`TrixContentExtension`, lexxy.js l. 5807 : `del → $applyStrikethrough`).
#    `<del>` est donc le seul choix qui survive AU rendu ET se réédite en
#    barré. Le souligné, lui, n'a aucun équivalent survivant : il est abandonné
#    (le texte reste), comme le surlignage.
class WordImport
  # Les refus sont NOMMÉS — l'écran et l'API les traduisent chacun dans leur
  # langue (un message dans la modale, un code d'erreur en JSON), jamais un
  # `invalid` fourre-tout.
  class Error < StandardError; end
  class MissingFile < Error; end       # aucun fichier envoyé
  class UnsupportedFile < Error; end   # .doc, .odt, .pdf, autre
  class TooLarge < Error; end          # > MAX_BYTES
  class Unreadable < Error; end        # pas un zip, pas de document.xml, XML cassé
  class EmptyDocument < Error; end     # lisible, mais aucun texte

  MAX_BYTES = 10.megabytes
  # Une entrée qui se décompresse au-delà de ça est une bombe, pas un document :
  # `document.xml` d'une thèse de 300 pages pèse quelques mégaoctets.
  MAX_UNZIPPED = 40.megabytes

  CONTENT_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document".freeze

  NS = {
    "w" => "http://schemas.openxmlformats.org/wordprocessingml/2006/main",
    "r" => "http://schemas.openxmlformats.org/officeDocument/2006/relationships"
  }.freeze

  # Les trois crans de titre de Lexxy (mesure ci-dessus), indexés comme le
  # gem les indexe : 0 = grand, 1 = moyen, 2 = petit.
  HEADINGS = %w[h2 h3 h4].freeze

  DOCUMENT = "word/document.xml".freeze
  NUMBERING = "word/numbering.xml".freeze
  STYLES = "word/styles.xml".freeze
  RELS = "word/_rels/document.xml.rels".freeze

  # Le séparateur de cellules d'un tableau aplati. Le point médian sépare sans
  # ressembler à de la ponctuation de phrase.
  CELLULE_SEP = " · ".freeze

  attr_reader :warnings

  # ── Les portes d'entrée ────────────────────────────────────────────────────

  # LA porte des deux contrôleurs (écran et API) : elle valide le fichier reçu
  # AVANT de le lire, puis convertit. Une seule règle « est-ce un .docx ? »,
  # une seule limite de taille, pour toutes les portes — un garde recopié est
  # un garde qui diverge.
  def self.lire!(file)
    raise MissingFile if file.blank?
    raise UnsupportedFile unless docx?(file)
    raise TooLarge if taille(file).to_i > MAX_BYTES

    new(octets(file))
  end

  # Le nom ET le type déclaré : Safari envoie parfois un type vide, et un
  # `.doc` renommé en `.docx` échouera de toute façon à l'ouverture du zip.
  def self.docx?(file)
    name = file.try(:original_filename).to_s
    type = file.try(:content_type).to_s.split(";").first.to_s.strip
    return true if type == CONTENT_TYPE
    return false if type.present? && type != "application/octet-stream" && type != "application/zip"

    name.match?(/\.docx\z/i)
  end

  def self.taille(file)
    return file.size if file.respond_to?(:size)

    file.to_s.bytesize
  end

  def self.octets(file)
    return file.read if file.respond_to?(:read)

    file.to_s
  end

  # ── Ajouter à la suite, sans coller deux vides ─────────────────────────────
  #
  # `append` recolle deux fragments HTML. Le piège : une note dont l'éditeur a
  # été ouvert sans qu'on écrive porte un `<div></div>` ou un `<p><br></p>`
  # vide, et l'import y ajouterait un trou. On rabote donc les blocs vides de
  # la fin de l'existant avant de coller.
  def self.joindre(existing, addition)
    left = raboter(existing.to_s)
    return addition if left.blank?
    return left if addition.blank?

    left + addition
  end

  # Retire les blocs VIDES en fin de fragment (`<p></p>`, `<p><br></p>`,
  # `<div><br></div>`, espaces insécables comprises).
  def self.raboter(html)
    previous = nil
    current = html.to_s.strip
    while current != previous
      previous = current
      current = current.sub(%r{<(p|div)\b[^>]*>(?:\s|&nbsp;|<br\s*/?>)*</\1>\s*\z}i, "").strip
    end
    current
  end

  # Le sanitiseur d'ActionText, celui de l'éditeur — recomposé ici comme
  # `ActionText::ContentHelper#sanitizer_allowed_tags` le fait, pour rester
  # juste le jour où l'app configurera `allowed_tags`.
  def self.sanitiser(html)
    mod = ActionText::ContentHelper
    tags = mod.allowed_tags ||
           (mod.sanitizer.class.allowed_tags + [ ActionText::Attachment.tag_name, "figure", "figcaption" ])
    attributes = mod.allowed_attributes ||
                 (mod.sanitizer.class.allowed_attributes + ActionText::Attachment::ATTRIBUTES)
    mod.sanitizer.sanitize(html, tags: tags, attributes: attributes, scrubber: mod.scrubber).to_s
  end

  # `source` : les octets du .docx (String) ou un IO. On passe par `lire!` en
  # temps normal ; ce constructeur reste public pour les tests unitaires.
  def initialize(source)
    @octets = source.respond_to?(:read) ? source.read : source.to_s
    @warnings = []
    @blocs = []
    convertir
  end

  # Le HTML prêt à écrire dans la note — SANITISÉ, donc identique à lui-même
  # après un second passage par le sanitiseur.
  def to_html = @html

  # Le texte brut du document, dans l'ordre (sert au garde « document vide »
  # et aux clients qui ne veulent pas parser).
  def plain_text = @plain_text

  private

  def convertir
    ouvrir
    @blocs = compacter(decouper(@body))
    @plain_text = @blocs.map { |b| b[:text] }.join("\n").strip
    # Un document sans un mot n'écrit RIEN : ni une note vide, ni une note
    # faite de trous. (Un document qui ne porte que des images tombe ici
    # aussi — l'avertissement seul ne vaut pas un contenu.)
    raise EmptyDocument if @plain_text.blank?

    # ── POURQUOI ON RETIRE LES SAUTS DE LIGNE ────────────────────────────────
    # Le sérialiseur du sanitiseur (libxml2) indente les listes : il pose un
    # `\n` entre `<ul>` et ses `<li>`. Ce blanc n'a AUCUN sens en HTML, mais il
    # empêche l'égalité qui compte — ActionText le rabote au passage en base,
    # si bien que « ce que le convertisseur a produit » et « ce qui est
    # stocké » différaient d'un blanc invisible. Le rendu est donc débarrassé
    # de tous ses `\n` ; c'est sûr parce que `echapper` garantit que le TEXTE
    # n'en contient jamais (un vrai retour à la ligne de Word est un `w:br`,
    # jamais un `\n` dans un `w:t`).
    @html = self.class.sanitiser(rendre(@blocs)).delete("\n")
  end

  # ── L'archive ──────────────────────────────────────────────────────────────

  def ouvrir
    Zip::File.open_buffer(StringIO.new(@octets)) do |zip|
      document = entree(zip, DOCUMENT)
      raise Unreadable if document.nil?

      @body = xml(document).at_xpath("//w:body", NS)
      raise Unreadable if @body.nil?

      @numerotations = lire_numerotations(entree(zip, NUMBERING))
      @styles = lire_styles(entree(zip, STYLES))
      @liens = lire_rels(entree(zip, RELS))
    end
  rescue Zip::Error, IOError => e
    raise Unreadable, e.message
  end

  # UNE entrée nommée, bornée. Rien d'autre n'est lu de l'archive.
  def entree(zip, name)
    entry = zip.find_entry(name)
    return nil if entry.nil?
    raise Unreadable, "entrée #{name} trop volumineuse" if entry.size.to_i > MAX_UNZIPPED

    entry.get_input_stream.read
  end

  # `strict` : un XML cassé LÈVE au lieu d'être « récupéré » en un arbre
  # fantaisiste. `nonet` : aucune résolution réseau. `noent` reste éteint,
  # donc aucune substitution d'entité externe (pas de XXE).
  def xml(source)
    Nokogiri::XML(source) { |config| config.strict.nonet }
  rescue Nokogiri::XML::SyntaxError => e
    raise Unreadable, e.message
  end

  # numId → { ilvl → numFmt }. Word passe par un `abstractNum` : `w:num` porte
  # l'identifiant utilisé dans le document, et pointe vers l'abstrait qui
  # décrit chaque niveau. `w:lvlOverride` prime quand il existe.
  def lire_numerotations(source)
    return {} if source.blank?

    doc = xml(source)
    abstract = doc.xpath("//w:abstractNum", NS).to_h do |node|
      [ node["w:abstractNumId"], formats(node) ]
    end

    doc.xpath("//w:num", NS).to_h do |node|
      target = node.at_xpath("./w:abstractNumId", NS)&.[]("w:val")
      [ node["w:numId"], (abstract[target] || {}).merge(formats(node)) ]
    end
  rescue Unreadable
    # Une numérotation illisible ne condamne pas le document : on retombe sur
    # la puce, qui est le format de très loin le plus fréquent.
    {}
  end

  def formats(node)
    node.xpath(".//w:lvl", NS).to_h do |lvl|
      [ lvl["w:ilvl"].to_i, lvl.at_xpath("./w:numFmt", NS)&.[]("w:val").to_s ]
    end
  end

  # styleId → nom normalisé. Word garde le nom ANGLAIS du style intégré
  # (`w:name val="heading 1"`) même en interface française, où l'identifiant
  # est localisé (`Titre1`) : on retient les deux et on interroge les deux.
  def lire_styles(source)
    return {} if source.blank?

    xml(source).xpath("//w:style", NS).to_h do |node|
      [ node["w:styleId"].to_s, node.at_xpath("./w:name", NS)&.[]("w:val").to_s ]
    end
  rescue Unreadable
    {}
  end

  # r:id → URL externe. Seules les relations EXTERNES sont retenues : un
  # `r:id` interne (une image, une note) n'a rien à faire dans un href.
  def lire_rels(source)
    return {} if source.blank?

    xml(source).xpath("//*[local-name()='Relationship']").to_h { |r| [ r["Id"].to_s, r["Target"].to_s ] }
  rescue Unreadable
    {}
  end

  # ── Découper le corps en blocs ─────────────────────────────────────────────

  def decouper(node)
    blocks = []
    node.element_children.each do |child|
      case child.name
      when "p"   then bloc_paragraphe(child, blocks)
      when "tbl" then bloc_tableau(child, blocks)
      when "sdt"
        content = child.at_xpath("./w:sdtContent", NS)
        blocks.concat(decouper(content)) if content
      end
    end
    blocks
  end

  def bloc_paragraphe(node, blocks)
    segments = inline(node)
    text = segments.map { |s| s[:text] }.join
    html = rendre_segments(segments)
    style = style_de(node)
    number = numerotation_de(node)

    if number
      blocks << { kind: :li, html: html, text: text, level: number[:level], ordered: number[:ordered] }
    elsif (tag = balise_de_titre(style)) && text.strip.present?
      blocks << { kind: :bloc, tag: tag, html: html, text: text }
    elsif citation?(style) && text.strip.present?
      blocks << { kind: :bloc, tag: "blockquote", html: html, text: text }
    else
      blocks << { kind: :bloc, tag: "p", html: html, text: text }
    end
  end

  # Un tableau : UNE LIGNE = UN `<p>`, cellules jointes par « · ». Lexxy n'a
  # pas de tableau ; aplatir garde tout le contenu et reste éditable.
  def bloc_tableau(node, blocks)
    node.xpath("./w:tr", NS).each do |row|
      cells = row.xpath("./w:tc", NS).map { |c| texte_brut(c).strip }.reject(&:blank?)
      next if cells.empty?

      text = cells.join(CELLULE_SEP)
      blocks << { kind: :bloc, tag: "p", html: echapper(text), text: text }
    end
  end

  # Paragraphes vides consécutifs réduits à UN SEUL ; les vides de tête et de
  # queue tombent (un document ne commence pas par un trou).
  def compacter(blocks)
    compacts = []
    blocks.each do |block|
      empty = block[:kind] == :bloc && block[:text].strip.blank?
      next if empty && (compacts.empty? || compacts.last[:text].strip.blank?)

      compacts << block
    end
    compacts.pop while compacts.any? && compacts.last[:kind] == :bloc && compacts.last[:text].strip.blank?
    compacts
  end

  # ── Le style d'un paragraphe ───────────────────────────────────────────────

  def style_de(node)
    id = node.at_xpath("./w:pPr/w:pStyle", NS)&.[]("w:val").to_s
    return nil if id.blank?

    { id: normaliser(id), nom: normaliser(@styles[id].to_s) }
  end

  def normaliser(value) = value.to_s.downcase.gsub(/[\s_-]/, "")

  # Title / Titre → titre GRAND, comme Heading 1 : dans un document réel, le
  # titre du document et le premier niveau jouent le même rôle visuel, et
  # Lexxy n'offre que trois crans.
  def balise_de_titre(style)
    return nil if style.nil?

    [ style[:id], style[:nom] ].each do |value|
      next if value.blank?
      return HEADINGS[0] if value.in?(%w[title titre titreprincipal])

      if (m = value.match(/\A(?:heading|titre)(\d)\z/))
        level = m[1].to_i
        return HEADINGS[0] if level <= 1
        return HEADINGS[1] if level == 2

        return HEADINGS[2]
      end
    end
    nil
  end

  def citation?(style)
    return false if style.nil?

    [ style[:id], style[:nom] ].any? { |v| v.present? && v.match?(/\A(?:intense)?(?:quote|citation)\z/) }
  end

  def numerotation_de(node)
    numpr = node.at_xpath("./w:pPr/w:numPr", NS)
    return nil if numpr.nil?

    num_id = numpr.at_xpath("./w:numId", NS)&.[]("w:val")
    return nil if num_id.blank? || num_id == "0"

    level = numpr.at_xpath("./w:ilvl", NS)&.[]("w:val").to_i
    format = @numerotations.dig(num_id.to_s, level).to_s
    { level: level, ordered: format.present? && format != "bullet" && format != "none" }
  end

  # ── Le contenu d'un paragraphe, segment par segment ────────────────────────
  #
  # Un segment = un morceau de texte et son habit (gras / italique / barré /
  # lien). Les segments ADJACENTS de même habit fusionnent avant d'être rendus :
  # Word découpe volontiers une phrase en cinq runs identiques (correcteur
  # orthographique, révisions), et cinq `<strong>` collés ne ressemblent pas à
  # ce que Lexxy écrit.
  def inline(node, habit = {})
    segments = []
    node.element_children.each do |child|
      case child.name
      when "r"         then segments.concat(segments_de_run(child, habit))
      when "hyperlink" then segments.concat(segments_de_lien(child, habit))
      when "ins"       then segments.concat(inline(child, habit))   # révision ACCEPTÉE
      when "del"       then next                                     # révision SUPPRIMÉE
      when "smartTag", "fldSimple", "sdt", "sdtContent", "bdo", "dir"
        segments.concat(inline(child, habit))
      end
    end
    segments
  end

  def segments_de_run(run, habit)
    rpr = run.at_xpath("./w:rPr", NS)
    own = habit.merge(
      bold: habit[:bold] || actif?(rpr, "b"),
      italic: habit[:italic] || actif?(rpr, "i"),
      strike: habit[:strike] || actif?(rpr, "strike") || actif?(rpr, "dstrike")
    )

    segments = []
    run.element_children.each do |child|
      case child.name
      when "t"
        # Le texte est lu VERBATIM : `xml:space="preserve"` est respecté par
        # construction, Nokogiri ne rabote pas le contenu d'un nœud texte.
        # `!= ""` et NON `present?` : une espace seule est du contenu (Word
        # découpe « gras espace italique » en trois runs, et `" ".present?`
        # est faux en ActiveSupport — le mot d'après se collerait au précédent).
        segments << own.merge(text: child.text) unless child.text == ""
      when "tab"                     then segments << own.merge(text: " ")
      when "br", "cr"                then segments << own.merge(text: nil, br: true)
      when "drawing", "pict", "object" then compter_image
      when "noBreakHyphen"           then segments << own.merge(text: "-")
      when "softHyphen"              then next
      when "sym"                     then next
      end
    end
    segments
  end

  # Un `w:val="0"` / `"false"` / `"none"` DÉSACTIVE la propriété : `<w:b w:val="0"/>`
  # existe dans les documents réels (un run gras dans un paragraphe gras).
  def actif?(rpr, name)
    return false if rpr.nil?

    node = rpr.at_xpath("./w:#{name}", NS)
    return false if node.nil?

    !node["w:val"].to_s.in?(%w[0 false off none])
  end

  # `r:id` → lien externe ; `w:anchor` seul (ancre interne au document) → texte
  # simple : un href vers un signet Word ne mène nulle part sur le web.
  def segments_de_lien(node, habit)
    target = @liens[node["r:id"].to_s]
    internal = target.blank?
    segments = inline(node, habit)
    return segments if internal || !target.match?(%r{\A(?:https?://|mailto:)}i)

    segments.map { |s| s.merge(href: target) }
  end

  def compter_image
    @images = @images.to_i + 1
    entry = @warnings.find { |w| w[:key] == "images_ignored" }
    if entry
      entry[:count] = @images
    else
      @warnings << { key: "images_ignored", count: @images }
    end
  end

  def texte_brut(node)
    node.xpath(".//w:t", NS).map(&:text).join(" ").squish
  end

  # ── Rendu ──────────────────────────────────────────────────────────────────

  def rendre_segments(segments)
    merged = fusionner(segments)
    merged.map { |s| habiller(s) }.join
  end

  def fusionner(segments)
    segments.each_with_object([]) do |segment, acc|
      previous = acc.last
      if previous && !previous[:br] && !segment[:br] && meme_habit?(previous, segment)
        previous[:text] = "#{previous[:text]}#{segment[:text]}"
      else
        acc << segment.dup
      end
    end
  end

  def meme_habit?(a, b)
    a[:bold] == b[:bold] && a[:italic] == b[:italic] && a[:strike] == b[:strike] && a[:href] == b[:href]
  end

  def habiller(segment)
    return "<br>" if segment[:br]

    html = echapper(segment[:text])
    html = "<del>#{html}</del>" if segment[:strike]
    html = "<em>#{html}</em>" if segment[:italic]
    html = "<strong>#{html}</strong>" if segment[:bold]
    html = %(<a href="#{echapper(segment[:href])}">#{html}</a>) if segment[:href]
    html
  end

  # Les blancs de mise en page du XML (retours à la ligne, retours chariot) ne
  # sont pas du contenu : ils deviennent une espace, ce qui garantit qu'aucun
  # `\n` de TEXTE n'entre dans le HTML (voir `convertir`).
  def echapper(text) = ERB::Util.html_escape(text.to_s.tr("\n\r", "  ")).to_s

  def rendre(blocks)
    output = +""
    index = 0
    while index < blocks.size
      if blocks[index][:kind] == :li
        finish = index
        finish += 1 while finish < blocks.size && blocks[finish][:kind] == :li
        output << rendre_liste(blocks[index...finish])
        index = finish
      else
        block = blocks[index]
        output << "<#{block[:tag]}>#{block[:html]}</#{block[:tag]}>"
        index += 1
      end
    end
    output
  end

  # Une suite d'items de liste CONSÉCUTIFS devient une seule liste, imbriquée
  # selon `w:ilvl`. Le niveau de référence est le PLUS PETIT du groupe (un
  # document peut ouvrir une liste à ilvl=1, ou sauter un niveau) ; tout ce qui
  # est plus profond devient l'enfant de l'item qui précède. Un changement de
  # format au même niveau (puces → numéros) ouvre une NOUVELLE liste : c'est
  # aussi ce que fait l'éditeur.
  def rendre_liste(items)
    level = items.map { |item| item[:level] }.min
    output = +""
    index = 0
    while index < items.size
      ordered = items[index][:ordered]
      body = +""
      while index < items.size && items[index][:level] == level && items[index][:ordered] == ordered
        current = items[index]
        index += 1
        finish = index
        finish += 1 while finish < items.size && items[finish][:level] > level
        children = items[index...finish]
        index = finish
        body << "<li>#{current[:html]}#{children.empty? ? '' : rendre_liste(children)}</li>"
      end
      output << (ordered ? "<ol>#{body}</ol>" : "<ul>#{body}</ul>")
    end
    output
  end
end

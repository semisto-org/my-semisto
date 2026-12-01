require "base64"
require "zip"
require "nokogiri"
require "stringio"

# Turns an ActiveStorage blob into a Claude content block Nova can actually read:
# text-like → text block ; PDF → document block ; image → image block ; .docx →
# extracted text block (ISC-117) ; anything else → a clear "format non lisible" note
# (ISC-99, graceful — never an error nor a hallucination). Size- and count-bounded so
# a big file can't blow the token budget (ISC-100). This is the single extraction path
# shared by message attachments (path b, NovaBrain) and "Docs & Files" tools (path a,
# NovaTools) — so .docx support reaches both at once (ISC-118).
class NovaFiles
  MAX_BYTES = 8.megabytes
  MAX_TEXT_CHARS = 20_000
  TEXT_TYPES = %w[text/plain text/markdown text/csv text/html application/json text/xml application/xml].freeze
  IMAGE_TYPES = %w[image/png image/jpeg image/webp image/gif].freeze
  # #840 — les bornes d'image recommandées par l'API Claude. Au-delà de 1568 px sur
  # le côté long, l'image est de toute façon réduite côté modèle : l'envoyer plus
  # grande ne s'achète qu'en latence et en tokens, sans rien apporter à la lecture.
  # 5 Mo est le plafond par image accepté par l'API — une photo de téléphone brute
  # le dépasse, alors que MAX_BYTES (8 Mo) la laissait passer vers un refus.
  MAX_IMAGE_EDGE = 1568
  MAX_IMAGE_BYTES = 5.megabytes
  DOCX_TYPE = "application/vnd.openxmlformats-officedocument.wordprocessingml.document".freeze
  DOCX_NS = { "w" => "http://schemas.openxmlformats.org/wordprocessingml/2006/main" }.freeze

  # → a single content block (Hash) for one blob.
  def self.block_for(blob)
    return note("fichier manquant") unless blob

    name = blob.filename.to_s
    type = blob.content_type.to_s
    if blob.byte_size.to_i > MAX_BYTES
      mb = (blob.byte_size / 1.megabyte.to_f).round(1)
      return note("« #{name} » est trop volumineux pour que je le lise (#{mb} Mo > #{MAX_BYTES / 1.megabyte} Mo)")
    end

    if text?(type, name)
      text = blob.download.to_s.dup.force_encoding("UTF-8").scrub[0, MAX_TEXT_CHARS]
      { type: "text", text: "Contenu de « #{name} » :\n#{text}" }
    elsif pdf?(type, name)
      { type: "document", source: { type: "base64", media_type: "application/pdf", data: Base64.strict_encode64(blob.download) } }
    elsif image?(type, name)
      image_block(blob, type, name)
    elsif docx?(type, name)
      text = docx_text(blob).to_s.dup.force_encoding("UTF-8").scrub[0, MAX_TEXT_CHARS]
      text.present? ? { type: "text", text: "Contenu de « #{name} » :\n#{text}" } : note("« #{name} » — document Word vide ou illisible")
    else
      note("« #{name} » (#{type.presence || 'type inconnu'}) — je ne sais pas encore lire ce format")
    end
  rescue => e
    note("impossible de lire « #{name} » : #{e.message}")
  end

  # → content blocks for a collection of attachments/blobs, bounded in count (ISC-100).
  def self.blocks_for(attachments, max: 5)
    items = Array(attachments).first(max)
    blocks = items.map { |a| block_for(a.respond_to?(:blob) ? a.blob : a) }
    if Array(attachments).size > max
      blocks << note("#{Array(attachments).size - max} fichier(s) supplémentaire(s) non lus (limite de #{max} par message)")
    end
    blocks
  end

  # #840 — l'image part dans les bornes utiles au modèle, jamais brute.
  def self.image_block(blob, type, name)
    image_block_from_bytes(blob.download, media_type: image_media_type(type, name), name: name)
  end

  # #1327 (ISC-1395) — LA MÊME BORNE, DEPUIS DES OCTETS.
  #
  # Toutes les images de Nova venaient d'un blob ActiveStorage, et la borne
  # (1568 px de côté long, 5 Mo) vivait derrière `blob.download`. L'aperçu d'une
  # photo de chantier, lui, arrive d'Immich : c'est une chaîne d'octets, elle n'a
  # aucune raison de transiter par un blob qu'il faudrait écrire puis effacer.
  # On coupe donc le fichier de la borne — le chemin de #840 passe simplement
  # par ici, et les deux appelants ont EXACTEMENT le même plafond. Deux bornes
  # recopiées auraient divergé au premier ajustement.
  def self.image_block_from_bytes(bytes, media_type: "image/jpeg", name: "image")
    media = IMAGE_TYPES.include?(media_type) ? media_type : "image/jpeg"
    bytes = downscale(bytes, media) || bytes
    if bytes.bytesize > MAX_IMAGE_BYTES
      mb = (bytes.bytesize / 1.megabyte.to_f).round(1)
      return note("« #{name} » est une image trop lourde pour que je la lise (#{mb} Mo > #{MAX_IMAGE_BYTES / 1.megabyte} Mo)")
    end

    { type: "image", source: { type: "base64", media_type: media, data: Base64.strict_encode64(bytes) } }
  end

  # Réduit au côté long recommandé, et RIEN d'autre — pas de recompression, pas de
  # changement de format. Renvoie nil quand il n'y a rien à faire ou quand l'image
  # est illisible pour libvips (fichier tronqué, format exotique) : on envoie alors
  # les octets d'origine. Dégrader la lecture serait pire que payer la taille.
  def self.downscale(bytes, media)
    require "vips" # chargé ici et pas au boot : sans libvips l'application démarre quand même
    image = Vips::Image.new_from_buffer(bytes, "")
    long_edge = [ image.width, image.height ].max
    return nil if long_edge <= MAX_IMAGE_EDGE

    image.resize(MAX_IMAGE_EDGE.to_f / long_edge).write_to_buffer(vips_suffix(media))
  rescue StandardError, LoadError => e
    Rails.logger.info("[NovaFiles] redimensionnement impossible (#{e.class}) — image envoyée telle quelle")
    nil
  end

  def self.vips_suffix(media)
    { "image/png" => ".png", "image/webp" => ".webp", "image/gif" => ".gif" }.fetch(media, ".jpg")
  end

  def self.note(msg) = { type: "text", text: "[#{msg}]" }

  def self.text?(type, name)  = TEXT_TYPES.include?(type) || name.match?(/\.(txt|md|markdown|csv|json|ya?ml|xml)\z/i)
  def self.pdf?(type, name)   = type == "application/pdf" || name.match?(/\.pdf\z/i)
  def self.image?(type, name) = IMAGE_TYPES.include?(type) || name.match?(/\.(png|jpe?g|webp|gif)\z/i)
  def self.docx?(type, name)  = type == DOCX_TYPE || name.match?(/\.docx\z/i)

  # Extract the plain text of a .docx (a zip): read word/document.xml and concat the
  # text of every <w:t> node, paragraphs (<w:p>) separated by newlines. Returns nil
  # if the document part is missing (caller degrades to a clear note). No new gem —
  # rubyzip + nokogiri are already in the bundle.
  def self.docx_text(blob)
    result = nil
    Zip::File.open_buffer(StringIO.new(blob.download)) do |zip|
      entry = zip.find_entry("word/document.xml")
      next unless entry
      xml = Nokogiri::XML(entry.get_input_stream.read)
      result = xml.xpath("//w:p", DOCX_NS).map { |p| p.xpath(".//w:t", DOCX_NS).map(&:text).join }.join("\n").strip
    end
    result
  end

  def self.image_media_type(type, name)
    return type if IMAGE_TYPES.include?(type)
    case name
    when /\.png\z/i  then "image/png"
    when /\.webp\z/i then "image/webp"
    when /\.gif\z/i  then "image/gif"
    else "image/jpeg"
    end
  end
end

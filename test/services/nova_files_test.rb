require "test_helper"

class NovaFilesTest < ActiveSupport::TestCase
  def blob(content, filename, type)
    ActiveStorage::Blob.create_and_upload!(io: StringIO.new(content), filename: filename, content_type: type)
  end

  # Build a minimal in-memory .docx (a zip with a single word/document.xml) carrying
  # the given marker text — no binary fixture committed.
  def docx_bytes(marker)
    xml = %(<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">) +
          %(<w:body><w:p><w:r><w:t>#{marker}</w:t></w:r></w:p></w:body></w:document>)
    buffer = Zip::OutputStream.write_buffer do |zos|
      zos.put_next_entry("word/document.xml")
      zos.write(xml)
    end
    buffer.string
  end

  # ISC-93 — texte lisible injecté.
  test "text file becomes a text block with its content" do
    block = NovaFiles.block_for(blob("Bonjour Nova", "note.txt", "text/plain"))
    assert_equal "text", block[:type]
    assert_includes block[:text], "Bonjour Nova"
  end

  # ISC-93 — PDF en bloc document.
  test "PDF becomes a document block" do
    block = NovaFiles.block_for(blob("%PDF-1.4 fake", "doc.pdf", "application/pdf"))
    assert_equal "document", block[:type]
    assert_equal "application/pdf", block[:source][:media_type]
    assert block[:source][:data].present?
  end

  # ISC-94 — image en bloc image (vision).
  test "image becomes an image block" do
    block = NovaFiles.block_for(blob("\x89PNG fake", "photo.png", "image/png"))
    assert_equal "image", block[:type]
    assert_equal "image/png", block[:source][:media_type]
  end

  # ISC-99 (refined) — format encore non supporté : note claire, pas d'erreur ni
  # d'hallucination. (.docx est désormais lu — cf. tests dédiés — donc on prouve la
  # dégradation propre sur .xlsx, qui reste hors périmètre.)
  test "unknown format degrades to a clear note" do
    block = NovaFiles.block_for(blob("PKxx", "tableur.xlsx",
      "application/vnd.openxmlformats-officedocument.spreadsheetml.sheet"))
    assert_equal "text", block[:type]
    assert_match(/je ne sais pas encore lire ce format/, block[:text])
  end

  # ISC-117 — un .docx est lu : son texte est extrait dans un bloc text.
  test "docx file becomes a text block with its extracted content" do
    block = NovaFiles.block_for(blob(docx_bytes("MARQUEUR-UNIQUE-1234"), "rapport.docx", NovaFiles::DOCX_TYPE))
    assert_equal "text", block[:type]
    assert_includes block[:text], "MARQUEUR-UNIQUE-1234"
  end

  # ISC-117 — détection .docx aussi par extension quand le content_type est générique.
  test "docx detected by extension extracts text" do
    block = NovaFiles.block_for(blob(docx_bytes("PAR-EXTENSION-99"), "note.docx", "application/octet-stream"))
    assert_equal "text", block[:type]
    assert_includes block[:text], "PAR-EXTENSION-99"
  end

  # ISC-100 — fichier trop gros : note bornée.
  test "oversized file degrades to a bounded note" do
    b = blob("x", "huge.txt", "text/plain")
    b.define_singleton_method(:byte_size) { 9.megabytes }
    assert_match(/trop volumineux/, NovaFiles.block_for(b)[:text])
  end

  # #840 — bornes d'image. Au-delà du côté long recommandé par l'API Claude,
  # l'image est réduite AVANT l'envoi : envoyer plus grand ne s'achète qu'en
  # latence et en tokens, pour une lecture identique.
  test "une image plus large que la borne est réduite avant l'envoi" do
    require "vips"
    bytes = Vips::Image.black(3000, 1200).write_to_buffer(".png")
    block = NovaFiles.block_for(blob(bytes, "grand-logo.png", "image/png"))

    assert_equal "image", block[:type]
    assert_equal "image/png", block[:source][:media_type]
    sent = Vips::Image.new_from_buffer(Base64.strict_decode64(block[:source][:data]), "")
    assert_equal NovaFiles::MAX_IMAGE_EDGE, [ sent.width, sent.height ].max
    assert_in_delta 1200.0 / 3000, sent.height.to_f / sent.width, 0.01, "les proportions sont conservées"
  end

  # Une image déjà dans les bornes part telle quelle — pas de recompression.
  test "une image déjà dans les bornes n'est pas retouchée" do
    require "vips"
    bytes = Vips::Image.black(800, 600).write_to_buffer(".png")
    block = NovaFiles.block_for(blob(bytes, "petit-logo.png", "image/png"))

    assert_equal bytes, Base64.strict_decode64(block[:source][:data])
  end

  # Une image illisible (fixture tronquée, format exotique, libvips absent) ne
  # doit RIEN casser : on envoie les octets d'origine.
  test "une image que libvips ne sait pas décoder part telle quelle" do
    bytes = "\x89PNG tronqué".b
    block = NovaFiles.block_for(blob(bytes, "cassé.png", "image/png"))

    assert_equal "image", block[:type]
    assert_equal bytes, Base64.strict_decode64(block[:source][:data])
  end

  # ISC-100 — nombre de fichiers borné.
  test "blocks_for caps the number of files and notes the overflow" do
    files = 7.times.map { |i| blob("f#{i}", "f#{i}.txt", "text/plain") }
    blocks = NovaFiles.blocks_for(files, max: 5)
    assert_equal 6, blocks.size
    assert_match(/non lus/, blocks.last[:text])
  end
end

require "test_helper"

class NovaToolsDocumentsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @nova = User.nova
    @project = Project.create!(hub: @hub, name: "Cercle Doc", kind: "circle", creator: users(:one))
    # Nova est auto-ajoutée à la création (ISC-83) — plus besoin d'ajout manuel.
    @tools = NovaTools.new(hub: @hub, project: nil, actor: @nova)
  end

  def document(title, text, project: @project)
    Recording.compose!(bucket: project, creator: users(:one),
                       recordable: Document.new(body: text), title: title)
  end

  # ISC-97 — découverte de Docs & Files.
  test "list_documents lists accessible documents" do
    document("Charte", "Notre charte")
    assert_match(/Document : Charte/, @tools.execute("list_documents", {}))
  end

  # ISC-95 — lecture du contenu (texte) d'un Document, en blocs.
  test "read_document returns the document body as a text block" do
    rec = document("Charte", "La forêt comestible nourrit l'Europe.")
    blocks = @tools.execute("read_document", { "recording_id" => rec.id })
    assert_kind_of Array, blocks
    assert_equal "text", blocks.first[:type]
    assert_match(/forêt comestible/, blocks.first[:text])
  end

  # ISC-96 — lecture d'un Upload (fichier) en bloc multimodal.
  test "read_document returns an Upload file as a content block" do
    upload = Upload.new
    upload.file.attach(io: StringIO.new("contenu du fichier"), filename: "guide.txt", content_type: "text/plain")
    rec = Recording.compose!(bucket: @project, creator: users(:one), recordable: upload, title: "Guide")
    blocks = @tools.execute("read_document", { "recording_id" => rec.id })
    assert_kind_of Array, blocks
    assert(blocks.any? { |b| b[:type] == "text" && b[:text].include?("contenu du fichier") })
  end

  # ISC-98 — un fichier EMBARQUÉ dans un ActionText body (pas seulement un attachment
  # « plat ») est lisible par Nova via body.embeds.
  test "read_document reads a file embedded in a rich-text body" do
    blob = ActiveStorage::Blob.create_and_upload!(
      io: StringIO.new("TEXTE-EMBARQUE-MARQ98"), filename: "embed.txt", content_type: "text/plain")
    doc = Document.new
    doc.body = ActionText::Content.new.append_attachables(blob)
    rec = Recording.compose!(bucket: @project, creator: users(:one), recordable: doc, title: "Doc avec embed")

    blocks = @tools.execute("read_document", { "recording_id" => rec.id })
    assert_kind_of Array, blocks
    assert(blocks.any? { |b| b[:type] == "text" && b[:text].include?("TEXTE-EMBARQUE-MARQ98") },
           "le fichier embarqué dans le rich-text doit être lu (ISC-98)")
  end

  # ISC-118 — un Upload .docx de « Docs & Files » est lu via le même chemin partagé.
  test "read_document reads a .docx Upload via the shared extraction path" do
    xml = %(<?xml version="1.0"?><w:document xmlns:w="http://schemas.openxmlformats.org/wordprocessingml/2006/main">) +
          %(<w:body><w:p><w:r><w:t>DOCX-DOCS-FILES-77</w:t></w:r></w:p></w:body></w:document>)
    bytes = Zip::OutputStream.write_buffer { |zos| zos.put_next_entry("word/document.xml"); zos.write(xml) }.string
    upload = Upload.new
    upload.file.attach(io: StringIO.new(bytes), filename: "convention.docx", content_type: NovaFiles::DOCX_TYPE)
    rec = Recording.compose!(bucket: @project, creator: users(:one), recordable: upload, title: "Convention")
    blocks = @tools.execute("read_document", { "recording_id" => rec.id })
    assert_kind_of Array, blocks
    assert(blocks.any? { |b| b[:type] == "text" && b[:text].include?("DOCX-DOCS-FILES-77") })
  end

  # ISC-102 — refus d'un document d'un projet dont Nova a été RETIRÉE (retirable, ISC-83).
  test "read_document refuses a document outside Nova's project access" do
    other = Project.create!(hub: @hub, name: "Privé", kind: "circle", creator: users(:one))
    other.project_memberships.where(user: @nova).destroy_all # admin retire Nova
    rec = document("Secret", "secret", project: other)
    assert_equal "Document introuvable ou hors de ton accès.",
                 @tools.execute("read_document", { "recording_id" => rec.id })
  end

  # ISC-101 — refus d'un document d'un autre hub (Nova y est membre mais hors hub courant).
  test "read_document refuses a recording from another hub" do
    other_hub = hubs(:catalunya)
    op = Project.create!(hub: other_hub, name: "X", kind: "circle", creator: users(:one))
    rec = document("X", "x", project: op)
    assert_equal "Document introuvable ou hors de ton accès.",
                 @tools.execute("read_document", { "recording_id" => rec.id })
  end
end

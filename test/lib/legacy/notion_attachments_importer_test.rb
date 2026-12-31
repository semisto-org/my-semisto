require "test_helper"

# G9.3 (reste) — Legacy::NotionAttachmentsImporter. On stube la couche HTTP du
# VRAI Legacy::NotionClient (pas de WebMock) : le stub renvoie les réponses JSON de
# l'API Notion et les octets de téléchargement, de sorte que la pagination ET la
# récursion réelles du client sont exercées de bout en bout. Fixtures locales
# (avatar.png, sample.txt) pour les octets « téléchargés ».
class LegacyNotionAttachmentsImporterTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  # ── Stub HTTP : (uri, headers) → corps String, comme Net::HTTP renverrait ────
  # Route les appels `blocks/{id}/children` (avec pagination) et les
  # téléchargements de fichiers signés. Enregistre les headers vus pour l'assert
  # « le token part bien en en-tête Authorization ».
  class HttpStub
    IMAGE_URL = "https://files.notion.so/f1/photo.png?sig=abc".freeze
    FILE_URL  = "https://files.notion.so/f2/notes.txt?sig=def".freeze

    attr_reader :seen_auth_headers

    def initialize(page_id, image_bytes, file_bytes)
      @page_id = page_id
      @image_bytes = image_bytes
      @file_bytes = file_bytes
      @seen_auth_headers = []
    end

    def call(uri, headers)
      @seen_auth_headers << headers["Authorization"] if headers["Authorization"]

      if uri.path.include?("/blocks/#{@page_id}/children")
        cursor = query_param(uri, "start_cursor")
        cursor == "c2" ? page_two : page_one
      elsif uri.path.include?("/blocks/BL1/children")
        nested_children
      elsif uri.to_s == IMAGE_URL
        @image_bytes
      elsif uri.to_s == FILE_URL
        @file_bytes
      else
        raise "URL inattendue dans le stub : #{uri}"
      end
    end

    private

    def query_param(uri, key)
      URI.decode_www_form(uri.query.to_s).to_h[key]
    end

    # Page 1 (haut niveau) : un bloc image hébergé, PLUS de pages.
    def page_one
      json(has_more: true, next_cursor: "c2", results: [
        { "type" => "image", "id" => "F1", "has_children" => false,
          "image" => { "type" => "file", "file" => { "url" => IMAGE_URL } } }
      ])
    end

    # Page 2 (haut niveau) : une puce avec enfants (récursion) + un fichier EXTERNE.
    def page_two
      json(has_more: false, next_cursor: nil, results: [
        { "type" => "bulleted_list_item", "id" => "BL1", "has_children" => true,
          "bulleted_list_item" => { "rich_text" => [] } },
        { "type" => "pdf", "id" => "EXT", "has_children" => false,
          "pdf" => { "type" => "external", "external" => { "url" => "https://example.com/x.pdf" } } }
      ])
    end

    # Enfant de la puce : un bloc fichier hébergé, nommé (fichier imbriqué).
    def nested_children
      json(has_more: false, next_cursor: nil, results: [
        { "type" => "file", "id" => "F2", "has_children" => false,
          "file" => { "type" => "file", "name" => "notes.txt",
                      "file" => { "url" => FILE_URL } } }
      ])
    end

    def json(has_more:, next_cursor:, results:)
      { "object" => "list", "results" => results,
        "has_more" => has_more, "next_cursor" => next_cursor }.to_json
    end
  end

  # ── Fabrique un événement + sa page (Document) via l'importeur calendrier ─────
  def import_event_with_page(page_id, with_page: true)
    body = with_page ? "Notes de la réunion.\n\n- point A\n- point B" : nil
    event = {
      notion_url: "https://app.notion.com/#{page_id}",
      libelle: "AG Semisto", start: "2024-04-05", end: nil, is_datetime: 0,
      heure: nil, lieu: nil, notes_property: nil, types: [], participant_emails: [],
      qui_raw: [], relationships: { design: [], formation: [], projet: [], pole: [] },
      page_body_markdown: body
    }
    Legacy::NotionCalendarImporter.new(hub: @hub, creator: @creator).run([ event ])
    ScheduleEntry.joins(:recording).find_by!(recordings: { title: "AG Semisto" })
  end

  def build_importer(page_id)
    stub = HttpStub.new(page_id, file_fixture("avatar.png").binread, file_fixture("sample.txt").binread)
    client = Legacy::NotionClient.new(token: "secret_xxx", http: stub)
    [ Legacy::NotionAttachmentsImporter.new(hub: @hub, creator: @creator, client: client), stub ]
  end

  def attached_filenames(document)
    document.reload.body.body.attachables.filter_map { |a| a.filename.to_s if a.respond_to?(:filename) }
  end

  # ── Attachement : récursion, image + fichier, externe ignoré ─────────────────
  test "attache les 2 fichiers hébergés (top-level + imbriqué) et ignore l'externe" do
    page_id = SecureRandom.hex(16)
    entry = import_event_with_page(page_id)
    assert entry.page.present?, "l'événement doit avoir une page (Document)"

    importer, = build_importer(page_id)
    report = importer.run

    assert_equal 1, report.events_with_files
    assert_equal 2, report.files_attached,        "un fichier top-level + un imbriqué (récursion)"
    assert_equal 1, report.files_ignored_external, "le bloc external est ignoré"
    assert_empty report.errors

    names = attached_filenames(entry.page)
    assert_equal 2, names.size
    assert_includes names, "photo.png", "nom dérivé de l'URL pour un bloc image sans nom"
    assert_includes names, "notes.txt", "nom explicite du bloc file imbriqué"
  end

  # ── Le token part en en-tête Authorization (jamais dans l'URL) ───────────────
  test "envoie le token en en-tête Bearer" do
    page_id = SecureRandom.hex(16)
    import_event_with_page(page_id)
    importer, stub = build_importer(page_id)
    importer.run

    assert stub.seen_auth_headers.any?, "au moins un appel API authentifié"
    assert stub.seen_auth_headers.all? { |h| h == "Bearer secret_xxx" }
  end

  # ── Idempotence : rejouer n'ajoute aucun doublon ─────────────────────────────
  test "rejeu = zéro doublon (skip des fichiers déjà présents)" do
    page_id = SecureRandom.hex(16)
    entry = import_event_with_page(page_id)

    build_importer(page_id).first.run
    assert_equal 2, attached_filenames(entry.page).size

    importer2, = build_importer(page_id)
    report2 = importer2.run

    assert_equal 0, report2.files_attached
    assert_equal 2, report2.files_skipped_existing
    assert_equal 2, attached_filenames(entry.page).size, "toujours 2 pièces jointes après rejeu"
  end

  # ── Événement SANS page mais AVEC fichiers → la page est créée ───────────────
  test "crée la page (Document) quand l'événement a des fichiers mais pas de page" do
    page_id = SecureRandom.hex(16)
    entry = import_event_with_page(page_id, with_page: false)
    assert_nil entry.page, "aucune page au départ"

    importer, = build_importer(page_id)
    report = importer.run

    assert_equal 1, report.pages_created
    assert entry.reload.page.present?, "la page doit être créée pour porter les fichiers"
    assert_equal 2, attached_filenames(entry.page).size
  end
end

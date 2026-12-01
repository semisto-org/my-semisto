require "test_helper"

# Étape Knowledge (lot B) — Legacy::KnowledgeImporter : projet d'archive,
# sections → dossiers Vault, articles → Documents ; deux formats de corps
# (HTML direct / dump Notion → texte extrait) + compteur de fidélité M3.
class LegacyKnowledgeImporterTest < ActiveSupport::TestCase
  LEGACY_CREATED = Time.zone.parse("2022-01-15 08:00:00")
  LEGACY_UPDATED = Time.zone.parse("2024-06-30 18:00:00")

  NOTION_DUMP = '{"object"=>"block", "id"=>"abc", "paragraph"=>{"rich_text"=>[' \
                '{"text"=>{"content"=>"Bonjour le monde", "link"=>nil}, "plain_text"=>"Bonjour le monde"}, ' \
                '{"text"=>{"content"=>"suite \"citée\"", "link"=>nil}, "plain_text"=>"suite \"citée\""}]}}'.freeze

  setup do
    @hub = hubs(:wallonie)
    @creator = users(:one)
  end

  def importer = Legacy::KnowledgeImporter.new(hub: @hub, creator: @creator)

  def section_row(overrides = {})
    { id: 1, name: "Recherche & Veille", position: 0, description: "Veille botanique",
      created_by_id: nil, created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def topic_row(overrides = {})
    { id: 1, section_id: 1, title: "MOOC Botanique", content: "<p>MOOC Botanique</p>",
      status: "published", author_name: "Julie", source_url: "https://example.org/mooc",
      tags: [ "botanique" ], pinned: false, reading_time_minutes: 1,
      created_at: LEGACY_CREATED, updated_at: LEGACY_UPDATED }.merge(overrides)
  end

  def ref(table, id) = LegacyRef.for(table, id)&.new_record

  test "crée le projet d'archive, les dossiers de section et les articles" do
    summary = importer.run(sections: [ section_row ],
                           topics: [ topic_row, topic_row(id: 2, section_id: nil, title: "Notion brut", content: NOTION_DUMP) ])

    project = @hub.projects.find_by(name: "Base de connaissances (archive)")
    assert_equal "circle", project.kind
    vault = project.tools.find_by(kind: "vault").root_recording

    # Section → dossier (Vault enfant) + « À propos ».
    folder = ref("knowledge_sections", 1)
    assert_instance_of Vault, folder
    assert_equal vault, folder.recording.parent
    assert_equal "Recherche & Veille", folder.recording.title
    assert folder.recording.children.exists?(recordable_type: "Document", title: "À propos")

    # Article HTML → Document dans le dossier, corps DIRECT + pied de métadonnées.
    doc = ref("knowledge_topics", 1)
    assert_equal folder.recording, doc.recording.parent
    assert_includes doc.body.to_s, "MOOC Botanique"
    assert_includes doc.body.to_s, "Julie"
    assert_includes doc.body.to_s, "https://example.org/mooc"
    assert_includes doc.body.to_s, "botanique"

    # Dump Notion (sans section → racine du vault) → texte extrait, pas de brut.
    notion_doc = ref("knowledge_topics", 2)
    assert_equal vault, notion_doc.recording.parent
    assert_includes notion_doc.body.to_s, "Bonjour le monde"
    assert_includes notion_doc.body.to_plain_text, 'suite "citée"' # échappements inspect décodés
    assert_not_includes notion_doc.body.to_s, '{"object"'

    # Compteur de fidélité M3 : chars source vs corps, par format.
    fidelity = summary[:fidelity]
    assert_equal 1, fidelity[:html_topics]
    assert_equal 1, fidelity[:notion_dumps]
    assert_equal 0, fidelity[:notion_dumps_unreadable]
    assert_equal "<p>MOOC Botanique</p>".length + NOTION_DUMP.length, fidelity[:source_chars]
    assert fidelity[:body_chars].positive?
  end

  test "timestamps legacy posés à la création" do
    importer.run(sections: [ section_row ], topics: [ topic_row ])
    assert_equal LEGACY_CREATED, ref("knowledge_sections", 1).created_at
    # NB : updated_at d'un Document est re-touché par ActionText à la pose du
    # corps (belongs_to :record, touch: true) — même comportement que les
    # documents Conceptio ; seul created_at porte la fidélité M2.
    assert_equal LEGACY_CREATED, ref("knowledge_topics", 1).created_at
  end

  test "rejeu × 2 = zéro doublon (projet, dossiers, articles)" do
    imp = importer
    imp.run(sections: [ section_row ], topics: [ topic_row, topic_row(id: 2, section_id: nil) ])

    assert_no_difference [ -> { Project.count }, -> { Vault.count }, -> { Document.count },
                           -> { Recording.count }, -> { LegacyRef.count } ] do
      summary = imp.run(sections: [ section_row ], topics: [ topic_row, topic_row(id: 2, section_id: nil) ])
      assert_equal 0, summary[:sections][:created] + summary[:topics][:created]
    end
  end

  test "section pas encore importée → article différé, réparé au rejeu" do
    imp = importer
    assert_no_difference -> { Document.count } do
      imp.run(topics: [ topic_row ]) # section 1 absente
    end
    assert LegacyUnresolvedRef.exists?(from_table: "knowledge_topics", target_table: "knowledge_sections")

    imp.run(sections: [ section_row ], topics: [ topic_row ])
    assert_equal ref("knowledge_sections", 1).recording, ref("knowledge_topics", 1).recording.parent
  end

  test "dump Notion sans plain_text → brut échappé en <pre>, compté illisible" do
    summary = importer.run(topics: [ topic_row(id: 3, section_id: nil, content: '{"object"=>"block", "type"=>"divider"}') ])
    doc = ref("knowledge_topics", 3)
    assert_includes doc.body.to_s, "divider"
    assert_equal 1, summary[:fidelity][:notion_dumps_unreadable]
  end
end

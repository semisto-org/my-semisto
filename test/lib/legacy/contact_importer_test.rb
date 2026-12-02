require "test_helper"

# Phase 6.2a — Legacy::ContactImporter. Données legacy SYNTHÉTIQUES inline (pas de
# fixtures partagées) : chaque `row` imite une ligne pré-jointe de l'ancienne app
# (`contacts` + ses `contact_tags`). Le hub cible est `hubs(:wallonie)` (a un admin
# fixture → Recording attribuable, comme dans contact_test).
class LegacyContactImporterTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  # --- Création / mapping (ISC-226) -----------------------------------------

  test "importing a person maps name to first/last and posts a LegacyRef" do
    rows = [ { id: 10, contact_type: "person", name: "Léa Martin", email: "lea@example.org",
               phone: "0499", region: "Namur", linkedin_url: "https://lnkd.in/lea", notes: "bénévole active" } ]

    report = nil
    assert_difference -> { @hub.contacts.count } => 1, -> { LegacyRef.count } => 1 do
      report = Legacy::ContactImporter.new(hub: @hub).run(rows)
    end

    c = LegacyRef.for("contacts", 10).new_record
    assert_equal "person", c.kind
    assert_equal "Léa", c.first_name
    assert_equal "Martin", c.last_name
    assert_equal "lea@example.org", c.email
    assert_equal "Namur", c.region
    assert_equal @hub, c.hub
    assert_equal 1, report.created
  end

  # Durcissement (UrlWeb) : un LinkedIn en texte libre ne fait pas tomber la
  # ligne ; il est laissé de côté. Une adresse sans schéma reçoit https://.
  test "a free-text LinkedIn is dropped and the row still imports" do
    rows = [ { id: 12, contact_type: "person", name: "Léa Martin", email: "lea12@exemple.org", linkedin_url: "voir son profil" },
             { id: 13, contact_type: "person", name: "Noé Martin", email: "noe13@exemple.org", linkedin_url: "javascript:alert(1)" },
             { id: 14, contact_type: "person", name: "Ana Martin", email: "ana14@exemple.org", linkedin_url: "www.linkedin.com/in/ana" } ]
    report = Legacy::ContactImporter.new(hub: @hub).run(rows)
    assert_equal 3, report.created
    assert_nil LegacyRef.for("contacts", 12).new_record.linkedin_url
    assert_nil LegacyRef.for("contacts", 13).new_record.linkedin_url
    assert_equal "https://www.linkedin.com/in/ana", LegacyRef.for("contacts", 14).new_record.linkedin_url
  end

  test "importing an organization maps name to organisation_name with kind organisation" do
    rows = [ { id: 20, contact_type: "organization", name: "Natagora ASBL", email: "info@natagora.be" } ]
    Legacy::ContactImporter.new(hub: @hub).run(rows)

    org = LegacyRef.for("contacts", 20).new_record
    assert_equal "organisation", org.kind
    assert_equal "Natagora ASBL", org.organisation_name
    assert_nil org.first_name
  end

  test "a single-token name becomes first_name only" do
    Legacy::ContactImporter.new(hub: @hub).run([ { id: 11, contact_type: "person", name: "Prince" } ])
    c = LegacyRef.for("contacts", 11).new_record
    assert_equal "Prince", c.first_name
    assert_nil c.last_name
  end

  # --- Idempotence (ISC-226) -------------------------------------------------

  test "replaying the same import produces zero duplicates" do
    rows = [
      { id: 20, contact_type: "organization", name: "Natagora", tags: [ "asso" ] },
      { id: 10, contact_type: "person", name: "Léa Martin", email: "lea@example.org",
        organization_id: 20, tags: [ "bénévole" ] }
    ]
    Legacy::ContactImporter.new(hub: @hub).run(rows)

    assert_no_difference [ -> { @hub.contacts.count }, -> { ContactLink.count },
                           -> { ContactTag.count }, -> { @hub.tags.count } ] do
      report = Legacy::ContactImporter.new(hub: @hub).run(rows)
      assert_equal 0, report.created
      assert_equal 2, report.unchanged
    end
  end

  # --- Fusion par email : n'écrase jamais un champ rempli (ISA 2026-07-02 c) --

  test "a row matching an existing email enriches only the blank fields" do
    existing = @hub.contacts.create!(kind: "person", first_name: "Original", email: "dup@example.org")
    # last_name et phone sont vides sur l'existant ; first_name est rempli.
    rows = [ { id: 30, contact_type: "person", name: "Écrasé Martin", email: "dup@example.org", phone: "0470" } ]

    assert_no_difference -> { @hub.contacts.count } do
      report = Legacy::ContactImporter.new(hub: @hub).run(rows)
      assert_equal 1, report.enriched
    end

    existing.reload
    assert_equal "Original", existing.first_name   # rempli → intouché
    assert_equal "Martin", existing.last_name       # vide → enrichi
    assert_equal "0470", existing.phone             # vide → enrichi
    assert_equal existing, LegacyRef.for("contacts", 30).new_record
  end

  test "email fusion is scoped to the target hub and to the same kind" do
    # Même email, kind différent : ne fusionne pas → deux contacts distincts.
    person = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "shared@example.org")
    rows = [ { id: 40, contact_type: "organization", name: "Shared Org", email: "shared@example.org" } ]

    assert_difference -> { @hub.contacts.count } => 1 do
      Legacy::ContactImporter.new(hub: @hub).run(rows)
    end
    org = LegacyRef.for("contacts", 40).new_record
    assert_not_equal person, org
    assert_equal "organisation", org.kind
  end

  test "a legacy contact with a blank email is created, never merged nor failing" do
    assert_difference -> { @hub.contacts.count } => 1 do
      Legacy::ContactImporter.new(hub: @hub).run([ { id: 50, contact_type: "person", name: "Sans Email" } ])
    end
    assert_nil LegacyRef.for("contacts", 50).new_record.email
  end

  # --- Tags : Tag partagé par hub + jointure ContactTag ----------------------

  test "legacy per-contact tag names become shared hub Tags and ContactTag joins" do
    rows = [ { id: 10, contact_type: "person", name: "Léa Martin",
               tags: [ "bénévole", "Formateur", "" ] } ]

    importer = Legacy::ContactImporter.new(hub: @hub)
    assert_difference -> { @hub.tags.count } => 2, -> { ContactTag.count } => 2 do
      importer.run(rows)
    end
    assert_equal 2, importer.tags_added # la chaîne vide est ignorée

    c = LegacyRef.for("contacts", 10).new_record
    assert_equal %w[Formateur bénévole], c.tags.pluck(:name).sort # tri Ruby, indépendant de la collation PG
  end

  test "a tag name already present in the hub is reused, not duplicated" do
    @hub.tags.create!(name: "bénévole")
    rows = [ { id: 10, contact_type: "person", name: "Léa", tags: [ "Bénévole" ] } ] # casse différente

    assert_no_difference -> { @hub.tags.count } do
      Legacy::ContactImporter.new(hub: @hub).run(rows)
    end
    c = LegacyRef.for("contacts", 10).new_record
    assert_equal [ "bénévole" ], c.tags.pluck(:name)
  end

  # --- Lien personne ↔ organisation via ContactLink (résolution étrangleur) ---

  test "organization_id resolves to the imported org and builds a ContactLink" do
    rows = [
      { id: 20, contact_type: "organization", name: "Natagora" },
      { id: 10, contact_type: "person", name: "Léa Martin", organization_id: 20 }
    ]

    importer = Legacy::ContactImporter.new(hub: @hub)
    assert_difference -> { ContactLink.count } => 1 do
      importer.run(rows) # org avant personne → résolution dès le premier run
    end
    assert_equal 1, importer.links_created
    assert_equal 0, importer.report.unresolved

    person = LegacyRef.for("contacts", 10).new_record
    org = LegacyRef.for("contacts", 20).new_record
    assert_includes person.linked_organisations, org
    assert_includes org.linked_people, person
  end

  test "an unresolvable organization_id is logged and heals on replay" do
    person_row = { id: 10, contact_type: "person", name: "Léa Martin", organization_id: 99 }

    # 1er run : l'org 99 n'existe pas encore → lien non résolu, jamais perdu.
    first = Legacy::ContactImporter.new(hub: @hub)
    assert_difference -> { LegacyUnresolvedRef.count } => 1 do
      assert_no_difference -> { ContactLink.count } do
        first.run([ person_row ])
      end
    end
    assert_equal 1, first.report.unresolved
    assert_equal 0, first.links_created

    # On importe l'org, puis on REJOUE la personne : le lien se répare.
    Legacy::ContactImporter.new(hub: @hub).run([ { id: 99, contact_type: "organization", name: "Tardive" } ])
    healed = Legacy::ContactImporter.new(hub: @hub)
    assert_difference -> { ContactLink.count } => 1 do
      healed.run([ person_row ])
    end
    assert_equal 1, healed.links_created
    person = LegacyRef.for("contacts", 10).new_record
    assert_equal "Tardive", person.linked_organisations.first.organisation_name
  end

  # --- Rapport de run --------------------------------------------------------

  test "the run report tallies created / enriched / unchanged / unresolved" do
    report = Legacy::ContactImporter.new(hub: @hub).run([
      { id: 20, contact_type: "organization", name: "Natagora" },
      { id: 10, contact_type: "person", name: "Léa", organization_id: 20 }
    ])
    assert_equal({ table: "contacts", created: 2, enriched: 0, unchanged: 0, unresolved: 0, skipped: 0, errors: [] }, report.to_h)
  end
end

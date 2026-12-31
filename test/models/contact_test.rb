require "test_helper"

class ContactTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie) # a un admin (fixtures) → creator attribuable
    @other_hub = hubs(:catalunya)
  end

  # ISC-35 — Contact est un Recordable : un Recording est créé à la création,
  # dans le projet HQ du hub.
  test "creating a contact auto-creates its Recording in the hub HQ project" do
    c = @hub.contacts.create!(kind: "person", first_name: "Léa", email: "lea@example.com")
    assert c.recording.present?, "le contact doit avoir un Recording"
    assert_equal "hq", c.recording.bucket.kind
    assert_equal @hub, c.recording.bucket.hub
  end

  test "Contact figures in the recordable registry" do
    assert_includes Recording::RECORDABLE_TYPES, "Contact"
  end

  # ISC-35 point 1 — liens personne ↔ organisation (bidirectionnels).
  test "linking a person to an organisation works both ways" do
    person = @hub.contacts.create!(kind: "person", first_name: "Léa")
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    person.linked_organisations << org
    assert_includes person.reload.linked_organisations, org
    assert_includes org.reload.linked_people, person
  end

  # Isolation — un ContactLink entre deux hubs est rejeté.
  test "a contact link across hubs is rejected" do
    person = @hub.contacts.create!(kind: "person", first_name: "Léa")
    foreign_org = @other_hub.contacts.create!(kind: "organisation", organisation_name: "Autre")
    link = ContactLink.new(person: person, organisation: foreign_org)
    assert_not link.valid?
  end

  # ISC-35 point 2 — tags scopés au hub, uniques par hub.
  test "tag name is unique per hub" do
    @hub.tags.create!(name: "bénévole")
    dup = @hub.tags.new(name: "bénévole")
    assert_not dup.valid?
    # même nom dans un autre hub = OK
    assert @other_hub.tags.new(name: "bénévole").valid?
  end

  test "a contact can be tagged" do
    c = @hub.contacts.create!(kind: "person", first_name: "Léa")
    tag = @hub.tags.create!(name: "formateur")
    c.tags << tag
    assert_includes c.reload.tags, tag
  end

  # ── #1176 (ISC-1099) — le nom se range à l'écriture ────────────────────────

  test "ISC-1099 — les espaces sont nettoyés à la création" do
    c = @hub.contacts.create!(kind: "person", first_name: "  Jean   Marie ", last_name: " Dupont Sec ")
    assert_equal "Jean Marie", c.first_name
    assert_equal "Dupont Sec", c.last_name
  end

  test "ISC-1099 — une chaîne vide redevient NULL, jamais une chaîne vide" do
    c = @hub.contacts.create!(kind: "person", first_name: "Léa", last_name: "   ")
    assert_nil c.last_name
    assert_equal "Léa", c.display_name, "jamais d'espace orphelin quand une moitié manque"
  end

  test "ISC-1099 — la casse n'est JAMAIS forcée à la saisie" do
    c = @hub.contacts.create!(kind: "person", first_name: "Marie-Claire", last_name: "van den Berg")
    assert_equal "van den Berg", c.reload.last_name
    c.update!(last_name: "McCarthy")
    assert_equal "McCarthy", c.reload.last_name
    c.update!(last_name: "PEETERS")
    assert_equal "PEETERS", c.reload.last_name, "le recasage est le geste de la passe, pas de la saisie"
  end

  test "ISC-1099 — le nettoyage vaut aussi à l'édition" do
    c = @hub.contacts.create!(kind: "person", first_name: "Léa")
    c.update!(first_name: "  Léa  Marie ")
    assert_equal "Léa Marie", c.reload.first_name
  end

  # ── #1176 (ISC-1104) — « Prénom NOM » dedans, « Prénom Nom » dehors ───────

  test "ISC-1104 — display_name met le nom de famille en capitales" do
    c = @hub.contacts.create!(kind: "person", first_name: "Arnaud", last_name: "Girardin")
    assert_equal "Arnaud GIRARDIN", c.display_name
    assert_equal "Arnaud Girardin", c.civil_name
  end

  test "ISC-1104 — la particule suit le nom dans les capitales, et reste civile dehors" do
    c = @hub.contacts.create!(kind: "person", first_name: "Marie-Claire", last_name: "van den Berg")
    assert_equal "Marie-Claire VAN DEN BERG", c.display_name
    assert_equal "Marie-Claire van den Berg", c.civil_name
  end

  test "ISC-1104 — replis en cascade, et jamais d'espace orphelin" do
    without_name = @hub.contacts.create!(kind: "person", first_name: "Arnaud")
    assert_equal "Arnaud", without_name.display_name
    assert_equal "Arnaud", without_name.civil_name

    without_first_name = @hub.contacts.create!(kind: "person", last_name: "Girardin")
    assert_equal "GIRARDIN", without_first_name.display_name
    assert_equal "Girardin", without_first_name.civil_name

    anonymous = @hub.contacts.create!(kind: "person", email: "x@example.com")
    assert_equal "x@example.com", anonymous.display_name
    assert_equal "x@example.com", anonymous.civil_name
  end

  test "ISC-1104 — une organisation garde sa raison sociale telle quelle" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora")
    assert_equal "Natagora", org.display_name
    assert_equal "Natagora", org.civil_name
  end

  test "ISC-1104 — le tri ORDRE_AFFICHAGE_SQL est insensible à la casse" do
    @hub.contacts.create!(kind: "person", first_name: "Arnaud", last_name: "GIRARDIN")
    @hub.contacts.create!(kind: "person", first_name: "Arnaud", last_name: "bauwens")
    @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Aubry")

    names = @hub.contacts.people.sorted_by_poster_name.map(&:civil_name)
    assert_equal [ "Arnaud bauwens", "Arnaud GIRARDIN", "Zoé Aubry" ], names,
                 "le tri porte sur la chaîne affichée, en minuscules — la casse n'y change rien"
  end

  # ── #1176 (ISC-1103) — la propagation depuis une édition à la main ────────

  test "ISC-1103 — renommer un contact dans Contacto resynchronise son Recording" do
    c = @hub.contacts.create!(kind: "person", first_name: "Arnaud", last_name: "Girardi")
    assert_equal "Arnaud GIRARDI", c.recording.title

    c.update!(last_name: "Girardin")

    assert_equal "Arnaud GIRARDIN", c.reload.recording.reload.title
  end
end

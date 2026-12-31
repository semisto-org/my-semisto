require "test_helper"

# #1176 — LA PASSE (ISC-1100 → ISC-1103) : simulation, écriture, idempotence,
# propagation. Le jeu d'essai reproduit le désordre réel du CRM : des fiches
# inversées, des casses cassées, et des cas que rien ne tranche.
class ContactNamesUniformisationTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other_hub = hubs(:catalunya)
  end

  # ── ISC-1102 — la simulation n'écrit RIEN ────────────────────────────────

  test "la simulation n'écrit rien — ni les valeurs, ni updated_at" do
    c = create("GIRARDIN", "Arnaud")
    before = c.updated_at

    rows = ContactNamesUniformisation.report(hubs: Hub.where(id: @hub.id))

    c.reload
    assert_equal "GIRARDIN", c.first_name
    assert_equal "Arnaud", c.last_name
    assert_equal before.to_i, c.updated_at.to_i, "la simulation ne doit pas toucher updated_at"
    row = rows.find { |l| l.id == c.id }
    assert_equal "redressée", row.state
    assert_equal "Arnaud", row.first_name_after
    assert_equal "Girardin", row.name_after
  end

  # ── ISC-1100 / ISC-1101 — l'écriture ─────────────────────────────────────

  test "l'écriture redresse les fiches inversées et recase les cassées" do
    reversed = create("GIRARDIN", "Arnaud")
    broken   = create("Alain", "PEETERS")
    right    = create("Christian", "Aubry")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal [ "Arnaud", "Girardin" ], [ reversed.reload.first_name, reversed.last_name ]
    assert_equal [ "Alain", "Peeters" ], [ broken.reload.first_name, broken.last_name ]
    assert_equal [ "Christian", "Aubry" ], [ right.reload.first_name, right.last_name ]
  end

  test "une fiche ambiguë n'est PAS redressée, et ressort dans le rapport" do
    ambiguous = create("PEETERS", "LEROUX")

    rows = ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    ambiguous.reload
    # La casse se répare, l'ORDRE non : c'est le travail manuel qui reste.
    assert_equal [ "Peeters", "Leroux" ], [ ambiguous.first_name, ambiguous.last_name ]
    row = rows.find { |l| l.id == ambiguous.id }
    assert row.ambiguous?, "la fiche doit être signalée ambiguë"
    assert_match "##{ambiguous.id}", ContactNamesUniformisation.ambiguous_to_text(rows)
  end

  test "un contact organisation n'est jamais touché par la passe" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "NATAGORA", first_name: "DUPONT")

    rows = ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal "DUPONT", org.reload.first_name
    assert_equal "NATAGORA", org.organisation_name
    assert_nil rows.find { |l| l.id == org.id }, "la passe ne parcourt que les personnes"
  end

  # ── Idempotence ──────────────────────────────────────────────────────────

  test "rejouer la passe sur un CRM déjà corrigé ne change RIEN" do
    create("GIRARDIN", "Arnaud")
    create("Alain", "PEETERS")
    create("Marie-Claire", "Van den Berg")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))
    seconds = ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal 0, seconds.count(&:change?), "second passage : aucune fiche ne doit changer"
  end

  # ── Le lexique du CRM (ISC-1100, règle 2) ────────────────────────────────

  test "un mot présent des DEUX côtés du CRM fait s'abstenir la règle 2" do
    # « Martin » est un prénom ET un nom de famille, et le CRM porte les deux.
    create("Martin", "Dubois")
    create("Sophie", "Martin")
    suspect = create("Dupont", "Martin")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal [ "Dupont", "Martin" ], [ suspect.reload.first_name, suspect.last_name ],
                 "Martin figure des deux côtés : ne rien inverser"
  end

  test "le lexique d'un hub ne décide jamais du CRM d'un autre hub" do
    # « Maëlle » n'est un prénom que dans le hub wallon.
    @hub.contacts.create!(kind: "person", first_name: "Maëlle", last_name: "Dubois")
    foreign = @other_hub.contacts.create!(kind: "person", first_name: "Peeters", last_name: "Maëlle")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @other_hub.id))

    assert_equal [ "Peeters", "Maëlle" ], [ foreign.reload.first_name, foreign.last_name ],
                 "aucune fuite inter-hubs : le lexique wallon n'existe pas ici"
  end

  # ── ISC-1103 — la propagation ────────────────────────────────────────────

  test "corriger un contact resynchronise le titre de son Recording" do
    c = create("GIRARDIN", "Arnaud")
    assert_equal "GIRARDIN ARNAUD", c.recording.title, "avant réparation, la fiche inversée crie — c'est le signal"

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal "Arnaud GIRARDIN", c.reload.recording.reload.title
  end

  test "corriger un contact lié à un membre resynchronise Member#name" do
    member = Member.for_email!("arnaud.girardin@example.com", name: "GIRARDIN Arnaud")
    c = create("GIRARDIN", "Arnaud", email: "arnaud.girardin@example.com")
    c.update!(member: member)

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal "Arnaud Girardin", member.reload.name, "Member#name porte le nom CIVIL (#1063, ISC-969)"
  end

  # ── Le rapport ───────────────────────────────────────────────────────────

  test "le rapport nomme la règle qui a conclu et compte par catégorie" do
    create("GIRARDIN", "Arnaud")
    create("Alain", "PEETERS")
    create("PEETERS", "LEROUX")

    rows = ContactNamesUniformisation.report(hubs: Hub.where(id: @hub.id))
    text = ContactNamesUniformisation.to_text(rows)

    assert_match "capitales", text
    assert_match "redressée", text
    assert_match "recasée", text
    assert_match(/1 ambiguë\(s\)/, text)
  end

  private

  def create(first_name, name, email: nil)
    @hub.contacts.create!(kind: "person", first_name: first_name, last_name: name, email: email)
  end
end

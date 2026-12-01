require "test_helper"

# #1176 — LA PASSE (ISC-1100 → ISC-1103) : simulation, écriture, idempotence,
# propagation. Le jeu d'essai reproduit le désordre réel du CRM : des fiches
# inversées, des casses cassées, et des cas que rien ne tranche.
class ContactNamesUniformisationTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @autre_hub = hubs(:catalunya)
  end

  # ── ISC-1102 — la simulation n'écrit RIEN ────────────────────────────────

  test "la simulation n'écrit rien — ni les valeurs, ni updated_at" do
    c = creer("GIRARDIN", "Arnaud")
    avant = c.updated_at

    lignes = ContactNamesUniformisation.rapport(hubs: Hub.where(id: @hub.id))

    c.reload
    assert_equal "GIRARDIN", c.first_name
    assert_equal "Arnaud", c.last_name
    assert_equal avant.to_i, c.updated_at.to_i, "la simulation ne doit pas toucher updated_at"
    ligne = lignes.find { |l| l.id == c.id }
    assert_equal "redressée", ligne.etat
    assert_equal "Arnaud", ligne.prenom_apres
    assert_equal "Girardin", ligne.nom_apres
  end

  # ── ISC-1100 / ISC-1101 — l'écriture ─────────────────────────────────────

  test "l'écriture redresse les fiches inversées et recase les cassées" do
    inversee = creer("GIRARDIN", "Arnaud")
    cassee   = creer("Alain", "PEETERS")
    juste    = creer("Christian", "Aubry")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal [ "Arnaud", "Girardin" ], [ inversee.reload.first_name, inversee.last_name ]
    assert_equal [ "Alain", "Peeters" ], [ cassee.reload.first_name, cassee.last_name ]
    assert_equal [ "Christian", "Aubry" ], [ juste.reload.first_name, juste.last_name ]
  end

  test "une fiche ambiguë n'est PAS redressée, et ressort dans le rapport" do
    ambigue = creer("PEETERS", "LEROUX")

    lignes = ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    ambigue.reload
    # La casse se répare, l'ORDRE non : c'est le travail manuel qui reste.
    assert_equal [ "Peeters", "Leroux" ], [ ambigue.first_name, ambigue.last_name ]
    ligne = lignes.find { |l| l.id == ambigue.id }
    assert ligne.ambigu?, "la fiche doit être signalée ambiguë"
    assert_match "##{ambigue.id}", ContactNamesUniformisation.ambigues_to_text(lignes)
  end

  test "un contact organisation n'est jamais touché par la passe" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "NATAGORA", first_name: "DUPONT")

    lignes = ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal "DUPONT", org.reload.first_name
    assert_equal "NATAGORA", org.organisation_name
    assert_nil lignes.find { |l| l.id == org.id }, "la passe ne parcourt que les personnes"
  end

  # ── Idempotence ──────────────────────────────────────────────────────────

  test "rejouer la passe sur un CRM déjà corrigé ne change RIEN" do
    creer("GIRARDIN", "Arnaud")
    creer("Alain", "PEETERS")
    creer("Marie-Claire", "Van den Berg")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))
    secondes = ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal 0, secondes.count(&:change?), "second passage : aucune fiche ne doit changer"
  end

  # ── Le lexique du CRM (ISC-1100, règle 2) ────────────────────────────────

  test "un mot présent des DEUX côtés du CRM fait s'abstenir la règle 2" do
    # « Martin » est un prénom ET un nom de famille, et le CRM porte les deux.
    creer("Martin", "Dubois")
    creer("Sophie", "Martin")
    suspecte = creer("Dupont", "Martin")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal [ "Dupont", "Martin" ], [ suspecte.reload.first_name, suspecte.last_name ],
                 "Martin figure des deux côtés : ne rien inverser"
  end

  test "le lexique d'un hub ne décide jamais du CRM d'un autre hub" do
    # « Maëlle » n'est un prénom que dans le hub wallon.
    @hub.contacts.create!(kind: "person", first_name: "Maëlle", last_name: "Dubois")
    etrangere = @autre_hub.contacts.create!(kind: "person", first_name: "Peeters", last_name: "Maëlle")

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @autre_hub.id))

    assert_equal [ "Peeters", "Maëlle" ], [ etrangere.reload.first_name, etrangere.last_name ],
                 "aucune fuite inter-hubs : le lexique wallon n'existe pas ici"
  end

  # ── ISC-1103 — la propagation ────────────────────────────────────────────

  test "corriger un contact resynchronise le titre de son Recording" do
    c = creer("GIRARDIN", "Arnaud")
    assert_equal "GIRARDIN ARNAUD", c.recording.title, "avant réparation, la fiche inversée crie — c'est le signal"

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal "Arnaud GIRARDIN", c.reload.recording.reload.title
  end

  test "corriger un contact lié à un membre resynchronise Member#name" do
    membre = Member.for_email!("arnaud.girardin@example.com", name: "GIRARDIN Arnaud")
    c = creer("GIRARDIN", "Arnaud", email: "arnaud.girardin@example.com")
    c.update!(member: membre)

    ContactNamesUniformisation.perform!(hubs: Hub.where(id: @hub.id))

    assert_equal "Arnaud Girardin", membre.reload.name, "Member#name porte le nom CIVIL (#1063, ISC-969)"
  end

  # ── Le rapport ───────────────────────────────────────────────────────────

  test "le rapport nomme la règle qui a conclu et compte par catégorie" do
    creer("GIRARDIN", "Arnaud")
    creer("Alain", "PEETERS")
    creer("PEETERS", "LEROUX")

    lignes = ContactNamesUniformisation.rapport(hubs: Hub.where(id: @hub.id))
    texte = ContactNamesUniformisation.to_text(lignes)

    assert_match "capitales", texte
    assert_match "redressée", texte
    assert_match "recasée", texte
    assert_match(/1 ambiguë\(s\)/, texte)
  end

  private

  def creer(prenom, nom, email: nil)
    @hub.contacts.create!(kind: "person", first_name: prenom, last_name: nom, email: email)
  end
end

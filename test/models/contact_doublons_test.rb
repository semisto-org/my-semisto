require "test_helper"

# 2026-10-22 — repérer les fiches qui décrivent la même personne (ou la même
# organisation), sans rien fusionner.
class ContactDoublonsTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
  end

  def groupe_de(contact)
    ContactDoublons.du_hub(@hub).find { |g| g.fiches.map { |f| f.contact.id }.include?(contact.id) }
  end

  test "même nom, casse, accents et ordre ignorés" do
    ancien = @hub.contacts.create!(kind: "person", first_name: "Lydie", last_name: "Lambot")
    stripe = @hub.contacts.create!(kind: "person", first_name: "lydie", last_name: "LAMBOT", email: "lc@example.org")
    inverse = @hub.contacts.create!(kind: "person", first_name: "Lambôt", last_name: "Lydie")

    groupe = groupe_de(ancien)
    assert_equal [ ancien.id, stripe.id, inverse.id ].sort, groupe.fiches.map { |f| f.contact.id }.sort
    assert_equal [ :nom ], groupe.raisons
  end

  test "un prénom seul ne rapproche personne" do
    a = @hub.contacts.create!(kind: "person", first_name: "Marie")
    @hub.contacts.create!(kind: "person", first_name: "Marie")

    assert_nil groupe_de(a)
  end

  test "même téléphone, quelle que soit sa saisie" do
    a = @hub.contacts.create!(kind: "person", first_name: "Paul", last_name: "Goethals", phone: "0475/12.34.56")
    b = @hub.contacts.create!(kind: "person", first_name: "P.", last_name: "G", phone: "+32 475 12 34 56")

    assert_equal [ a.id, b.id ].sort, groupe_de(a).fiches.map { |f| f.contact.id }.sort
    assert_equal [ :telephone ], groupe_de(a).raisons
  end

  test "organisations : raison sociale sans forme juridique, et numéro de TVA" do
    a = @hub.contacts.create!(kind: "organisation", organisation_name: "Natagora ASBL")
    b = @hub.contacts.create!(kind: "organisation", organisation_name: "natagora")
    c = @hub.contacts.create!(kind: "organisation", organisation_name: "Nat. (siège)", vat_number: "BE0790.631.657")
    @hub.contacts.create!(kind: "organisation", organisation_name: "Autre", vat_number: "BE 0790 631 657").tap do |d|
      assert_equal [ c.id, d.id ].sort, groupe_de(c).fiches.map { |f| f.contact.id }.sort
    end

    assert_equal [ a.id, b.id ].sort, groupe_de(a).fiches.map { |f| f.contact.id }.sort
  end

  test "une personne et une organisation ne se rapprochent jamais" do
    org = @hub.contacts.create!(kind: "organisation", organisation_name: "Jean Dupont", email: "info@dupont.exemple.be")
    @hub.contacts.create!(kind: "person", first_name: "Jean", last_name: "Dupont", email: "info@dupont.exemple.be")

    assert_nil groupe_de(org)
  end

  test "la fiche à garder est celle qui porte le plus" do
    vide = @hub.contacts.create!(kind: "person", first_name: "Zoé", last_name: "Nys")
    inscrite = @hub.contacts.create!(kind: "person", first_name: "Zoe", last_name: "NYS", email: "zoe@example.org")
    Participant.create!(contact: inscrite)

    groupe = groupe_de(vide)
    assert_equal inscrite.id, groupe.a_garder.contact.id
    assert_equal [ vide.id ], groupe.a_absorber.map { |f| f.contact.id }
    assert_equal 1, groupe.a_garder.liens[:inscriptions]
  end

  test "un autre hub n'est jamais regardé" do
    autre = Hub.where.not(id: @hub.id).first
    a = @hub.contacts.create!(kind: "person", first_name: "Anne", last_name: "Dethier")
    autre.contacts.create!(kind: "person", first_name: "Anne", last_name: "Dethier")

    assert_nil groupe_de(a)
  end
end

require "test_helper"

# #1110 (ISC-1023) — LA PERSONNE EXTÉRIEURE, RETROUVÉE OU CRÉÉE.
#
# « Un Contact peut être créé depuis l'écran d'attribution, sans quitter la page
# — sinon la fonction n'est utilisable qu'en préparant ses contacts à l'avance,
# ce que personne ne fera. » La règle vit au modèle pour que l'écran, l'API et
# la console retrouvent le MÊME contact plutôt que d'en semer un par réunion.
class ContactForVoiceTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @elsewhere = hubs(:catalunya)
  end

  def create(name, email: nil, hub: @hub)
    Contact.find_or_create_person!(hub: hub, name: name, email: email)
  end

  test "un nom seul suffit — l'e-mail d'un invité de visio, on ne l'a presque jamais" do
    contact = create("Coralie Haddadi")

    assert contact.persisted?
    assert_equal "person", contact.kind
    assert_equal @hub.id, contact.hub_id
    assert_equal "Coralie HADDADI", contact.display_name # #1176 (ISC-1104) — « Prénom NOM » à l'écran
    assert_equal "Coralie Haddadi", contact.civil_name
    assert_nil contact.email
  end

  test "deux personnes sans e-mail cohabitent — l'unicité de #1016 ne bloque pas le vide" do
    create("Coralie Haddadi")

    assert_difference -> { @hub.contacts.count }, 1 do
      create("Bruno Sansmail")
    end
  end

  test "le même nom ne crée pas un doublon par réunion" do
    first = create("Coralie Haddadi")

    assert_no_difference -> { @hub.contacts.count } do
      assert_equal first, create("coralie   haddadi")
    end
  end

  test "l'e-mail prime sur le nom : une personne qui s'est mariée reste la même" do
    existing = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi",
                                     email: "coralie@example.org")

    assert_equal existing, create("Coralie Dupont", email: "CORALIE@example.org")
  end

  test "un nom composé garde tout ce qui suit le premier espace" do
    contact = create("Jean Pierre De La Fontaine")

    assert_equal "Jean", contact.first_name
    assert_equal "Pierre De La Fontaine", contact.last_name
  end

  test "un contact du même nom dans un AUTRE hub n'est jamais réutilisé" do
    elsewhere = create("Coralie Haddadi", hub: @elsewhere)

    here = create("Coralie Haddadi")
    assert_not_equal elsewhere.id, here.id
    assert_equal @hub.id, here.hub_id
  end

  test "une ORGANISATION du même nom n'est pas confondue avec une personne" do
    @hub.contacts.create!(kind: "organisation", organisation_name: "Coralie Haddadi")

    contact = create("Coralie Haddadi")
    assert contact.person?
  end

  test "un nom vide est un refus, pas un contact fantôme" do
    assert_raises(ArgumentError) { create("   ") }
  end
end

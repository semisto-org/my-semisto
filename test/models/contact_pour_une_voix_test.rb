require "test_helper"

# #1110 (ISC-1023) — LA PERSONNE EXTÉRIEURE, RETROUVÉE OU CRÉÉE.
#
# « Un Contact peut être créé depuis l'écran d'attribution, sans quitter la page
# — sinon la fonction n'est utilisable qu'en préparant ses contacts à l'avance,
# ce que personne ne fera. » La règle vit au modèle pour que l'écran, l'API et
# la console retrouvent le MÊME contact plutôt que d'en semer un par réunion.
class ContactPourUneVoixTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @ailleurs = hubs(:catalunya)
  end

  def creer(nom, email: nil, hub: @hub)
    Contact.trouver_ou_creer_personne!(hub: hub, nom: nom, email: email)
  end

  test "un nom seul suffit — l'e-mail d'un invité de visio, on ne l'a presque jamais" do
    contact = creer("Coralie Haddadi")

    assert contact.persisted?
    assert_equal "person", contact.kind
    assert_equal @hub.id, contact.hub_id
    assert_equal "Coralie HADDADI", contact.display_name # #1176 (ISC-1104) — « Prénom NOM » à l'écran
    assert_equal "Coralie Haddadi", contact.nom_civil
    assert_nil contact.email
  end

  test "deux personnes sans e-mail cohabitent — l'unicité de #1016 ne bloque pas le vide" do
    creer("Coralie Haddadi")

    assert_difference -> { @hub.contacts.count }, 1 do
      creer("Bruno Sansmail")
    end
  end

  test "le même nom ne crée pas un doublon par réunion" do
    premiere = creer("Coralie Haddadi")

    assert_no_difference -> { @hub.contacts.count } do
      assert_equal premiere, creer("coralie   haddadi")
    end
  end

  test "l'e-mail prime sur le nom : une personne qui s'est mariée reste la même" do
    existant = @hub.contacts.create!(kind: "person", first_name: "Coralie", last_name: "Haddadi",
                                     email: "coralie@example.org")

    assert_equal existant, creer("Coralie Dupont", email: "CORALIE@example.org")
  end

  test "un nom composé garde tout ce qui suit le premier espace" do
    contact = creer("Jean Pierre De La Fontaine")

    assert_equal "Jean", contact.first_name
    assert_equal "Pierre De La Fontaine", contact.last_name
  end

  test "un contact du même nom dans un AUTRE hub n'est jamais réutilisé" do
    ailleurs = creer("Coralie Haddadi", hub: @ailleurs)

    ici = creer("Coralie Haddadi")
    assert_not_equal ailleurs.id, ici.id
    assert_equal @hub.id, ici.hub_id
  end

  test "une ORGANISATION du même nom n'est pas confondue avec une personne" do
    @hub.contacts.create!(kind: "organisation", organisation_name: "Coralie Haddadi")

    contact = creer("Coralie Haddadi")
    assert contact.person?
  end

  test "un nom vide est un refus, pas un contact fantôme" do
    assert_raises(ArgumentError) { creer("   ") }
  end
end

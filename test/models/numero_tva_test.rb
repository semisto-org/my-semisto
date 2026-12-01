require "test_helper"

# Listing clients annuel (audit comptable, priorité 5) — le n° de TVA d'un tiers,
# rangé et contrôlé comme le fait aussi `numero_tva_controller.js`.
class NumeroTvaTest < ActiveSupport::TestCase
  test "le numéro se range : préfixe, majuscules, sans espace ni point, zéro de tête" do
    assert_equal "BE0790631657", NumeroTva.normalize("be 0790.631.657")
    assert_equal "BE0790631657", NumeroTva.normalize("0790 631 657")
    assert_equal "BE0790631657", NumeroTva.normalize("790631657")
    assert_equal "BE0790631657", NumeroTva.normalize("BE790631657")
    assert_equal "FR12345678901", NumeroTva.normalize("fr 12 345 678 901")
    assert_nil NumeroTva.normalize("  ")
  end

  test "un numéro belge doit avoir dix chiffres et une clé modulo 97 juste" do
    assert NumeroTva.valid?("BE0790.631.657")
    assert NumeroTva.valid?("BE0412345614")
    assert_not NumeroTva.valid?("BE0790631658"), "clé fausse"
    assert_not NumeroTva.valid?("BE2790631657"), "commence par 2"
    assert_not NumeroTva.valid?("BE07906316"), "trop court"
  end

  test "un numéro étranger se contrôle sur la forme" do
    assert NumeroTva.valid?("FR12345678901")
    assert NumeroTva.valid?("NL123456789B01")
    assert_not NumeroTva.valid?("F1234")
    assert_not NumeroTva.valid?("12")
  end

  test "un contact range son numéro et refuse un numéro faux, sans bloquer un ancien numéro" do
    hub = hubs(:wallonie)
    contact = hub.contacts.create!(kind: "organisation", organisation_name: "Commune d'Essai", vat_number: "0412.345.614")
    assert_equal "BE0412345614", contact.vat_number

    assert_not contact.update(vat_number: "BE0412345615")
    assert contact.errors.of_kind?(:vat_number, :invalid_vat_number)
    assert_match(/clé de contrôle/, contact.errors.full_messages.to_sentence)

    contact.reload.update_column(:vat_number, "XX")
    assert contact.update(phone: "081 00 00 00"), "un numéro historique ne bloque pas une autre correction"
  end
end

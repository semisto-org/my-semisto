require "test_helper"

# Listing clients annuel (audit comptable, priorité 5) — le n° de TVA d'un tiers,
# rangé et contrôlé comme le fait aussi `vat_number_controller.js`.
class VatNumberTest < ActiveSupport::TestCase
  test "le numéro se range : préfixe, majuscules, sans espace ni point, zéro de tête" do
    assert_equal "BE0790631657", VatNumber.normalize("be 0790.631.657")
    assert_equal "BE0790631657", VatNumber.normalize("0790 631 657")
    assert_equal "BE0790631657", VatNumber.normalize("790631657")
    assert_equal "BE0790631657", VatNumber.normalize("BE790631657")
    assert_equal "FR12345678901", VatNumber.normalize("fr 12 345 678 901")
    assert_nil VatNumber.normalize("  ")
  end

  test "un numéro belge doit avoir dix chiffres et une clé modulo 97 juste" do
    assert VatNumber.valid?("BE0790.631.657")
    assert VatNumber.valid?("BE0412345614")
    assert_not VatNumber.valid?("BE0790631658"), "clé fausse"
    assert_not VatNumber.valid?("BE2790631657"), "commence par 2"
    assert_not VatNumber.valid?("BE07906316"), "trop court"
  end

  test "un numéro étranger se contrôle sur la forme" do
    assert VatNumber.valid?("FR12345678901")
    assert VatNumber.valid?("NL123456789B01")
    assert_not VatNumber.valid?("F1234")
    assert_not VatNumber.valid?("12")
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

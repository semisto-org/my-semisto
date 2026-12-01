require "test_helper"

# Le logo d'un compte et la date en petit calendrier, sur la fiche d'une pièce
# (bloc « Mouvements rapprochés »).
class AdministratioComptesHelperTest < ActionView::TestCase
  include AdministratioHelper

  def compte(name, kind: "bank", iban: "")
    CashAccount.new(name: name, kind: kind, iban: iban)
  end

  test "la marque se reconnaît au nom, sans casse" do
    assert_equal "stripe", compte_logo_cle(compte("Stripe"))
    assert_equal "triodos", compte_logo_cle(compte("Compte TRIODOS courant"))
    assert_equal "belfius", compte_logo_cle(compte("belfius épargne"))
  end

  test "la caisse a son icône, quel que soit son nom" do
    assert_equal "caisse", compte_logo_cle(compte("Caisse — Yggdrasil", kind: "cash"))
  end

  test "ING ne se confond pas avec un mot qui le contient" do
    assert_equal "ing", compte_logo_cle(compte("ING Business"))
    assert_nil compte_logo_cle(compte("Compte Shopping"))
  end

  test "un compte inconnu se replie sur ses initiales" do
    html = compte_logo(compte("Crédit agricole"))
    assert_includes html, 'data-logo="initiales"'
    assert_includes html, ">CA</text>"
    assert_includes html, 'aria-label="Crédit agricole"'
  end

  test "les initiales sont échappées" do
    assert_includes compte_logo(compte("<b> x")), ">BX</text>"
    assert_not_includes compte_logo(compte("<script>")), "<script>"
  end

  test "un logo de marque porte sa couleur" do
    html = compte_logo(compte("Stripe"))
    assert_includes html, 'data-logo="stripe"'
    assert_includes html, "#635bff"
  end

  test "pas de compte, pas de logo" do
    assert_nil compte_logo(nil)
  end

  test "la date en calendrier : mois abrégé sans point, jour, année" do
    html = calendrier_date(Date.new(2026, 7, 20))
    assert_includes html, ">juil</span>"
    assert_includes html, ">20</span>"
    assert_includes html, ">2026</span>"
    assert_includes html, 'title="20 juillet 2026"'
  end
end

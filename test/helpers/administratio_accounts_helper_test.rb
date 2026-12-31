require "test_helper"

# Le logo d'un compte et la date en petit calendrier, sur la fiche d'une pièce
# (bloc « Mouvements rapprochés »).
class AdministratioAccountsHelperTest < ActionView::TestCase
  include AdministratioHelper

  def account(name, kind: "bank", iban: "")
    CashAccount.new(name: name, kind: kind, iban: iban)
  end

  test "la marque se reconnaît au nom, sans casse" do
    assert_equal "stripe", account_logo_key(account("Stripe"))
    assert_equal "triodos", account_logo_key(account("Compte TRIODOS courant"))
    assert_equal "belfius", account_logo_key(account("belfius épargne"))
  end

  test "la caisse a son icône, quel que soit son nom" do
    assert_equal "caisse", account_logo_key(account("Caisse — Yggdrasil", kind: "cash"))
  end

  test "ING ne se confond pas avec un mot qui le contient" do
    assert_equal "ing", account_logo_key(account("ING Business"))
    assert_nil account_logo_key(account("Compte Shopping"))
  end

  test "un compte inconnu se replie sur ses initiales" do
    html = account_logo(account("Crédit agricole"))
    assert_includes html, 'data-logo="initiales"'
    assert_includes html, ">CA</text>"
    assert_includes html, 'aria-label="Crédit agricole"'
  end

  test "les initiales sont échappées" do
    assert_includes account_logo(account("<b> x")), ">BX</text>"
    assert_not_includes account_logo(account("<script>")), "<script>"
  end

  test "un logo de marque porte sa couleur" do
    html = account_logo(account("Stripe"))
    assert_includes html, 'data-logo="stripe"'
    assert_includes html, "#635bff"
  end

  test "pas de compte, pas de logo" do
    assert_nil account_logo(nil)
  end

  test "la date en calendrier : mois abrégé sans point, jour, année" do
    html = calendar_date(Date.new(2026, 7, 20))
    assert_includes html, ">juil</span>"
    assert_includes html, ">20</span>"
    assert_includes html, ">2026</span>"
    assert_includes html, 'title="20 juillet 2026"'
  end
end

require "test_helper"

# #253 — formats FR : helper heures + pluralisations.
class FrFormatsHelperTest < ActionView::TestCase
  include ApplicationHelper

  test "hours_label formats thousands with a thin space and trims .0" do
    assert_equal "3 847 h", hours_label(3847.0)
    assert_equal "1 234 h", hours_label(1234)
    assert_equal "0 h", hours_label(0)
  end

  test "hours_label keeps a decimal with a French comma" do
    assert_equal "2,5 h", hours_label(2.5)
  end

  # 2026-09-21 — LE QUART D'HEURE SURVIT À L'AFFICHAGE. Le pas de saisie est
  # 0,25 partout (tiroir, pointage collectif, édition d'une ligne) ; l'arrondi au
  # dixième rendait « 3,3 h » pour 3 h 15 — un chiffre jamais tapé, et plus grand
  # que le vrai. Les zéros de queue restent absents : un demi reste « 2,5 h ».
  test "hours_label garde le quart d'heure exact" do
    assert_equal "3,25 h", hours_label(3.25)
    assert_equal "7,75 h", hours_label(7.75)
    assert_equal "1 234,25 h", hours_label(1234.25)
    assert_equal "2,5 h", hours_label(2.50)
    assert_equal "0,33 h", hours_label(0.3333)
  end

  test "abonnes_count pluralises (0 and 1 singular in French, n plural)" do
    assert_equal "0 abonné", I18n.t("ui.abonnes_count", count: 0, locale: :fr)
    assert_equal "1 abonné", I18n.t("ui.abonnes_count", count: 1, locale: :fr)
    assert_equal "2 abonnés", I18n.t("ui.abonnes_count", count: 2, locale: :fr)
  end

  test "x_personnes_actives_24h pluralises" do
    assert_equal "1 personne active ces dernières 24 h", I18n.t("ui.x_personnes_actives_24h", count: 1, locale: :fr)
    assert_equal "3 personnes actives ces dernières 24 h", I18n.t("ui.x_personnes_actives_24h", count: 3, locale: :fr)
  end
end

require "test_helper"

# 2026-10-21 — retour de Michael : pour un ancien du collectif, c'est l'adresse
# PERSO qui reste, même si le compte vit sous son @semisto.org fermée.
class FusionAdressesTest < ActiveSupport::TestCase
  setup do
    @user = users(:one) # le compte, sous l'adresse « @semisto.org »
    @perso = Member.create!(email: "one.perso@exemple.org", name: "One", locale: "fr")
  end

  test "garder l'adresse perso d'une fiche sans compte : le compte survit, l'adresse perso devient principale, l'ancienne est oubliée" do
    fusion = FusionAdresses.new(garder_email: "one.perso@exemple.org", absorber_email: @user.email_address, oublier: true)
    assert_equal :fiche_vers_compte, fusion.mode

    personne = fusion.perform!
    assert_equal @user.member, personne
    assert_equal "one.perso@exemple.org", personne.email
    assert_equal "one.perso@exemple.org", @user.reload.email_address
    assert_empty personne.secondary_emails, "l'adresse fermée ne reste pas"
    assert_nil User.find_by_any_email("one@example.com")
    assert_not Member.exists?(@perso.id)
  end

  test "sans OUBLIER, l'adresse absorbée reste en secondaire" do
    personne = FusionAdresses.new(garder_email: @user.email_address, absorber_email: "one.perso@exemple.org").perform!
    assert_equal @user.email_address, personne.email
    assert_equal [ "one.perso@exemple.org" ], personne.secondary_emails.map(&:email)
  end

  test "deux comptes : l'acteur est exigé" do
    fusion = FusionAdresses.new(garder_email: @user.email_address, absorber_email: users(:two).email_address)
    assert_raises(FusionAdresses::Error) { fusion.perform! }
  end
end

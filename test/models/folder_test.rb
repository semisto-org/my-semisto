require "test_helper"

# #824 — l'icône et l'ordre d'un dossier, au niveau du modèle.
class FolderTest < ActiveSupport::TestCase
  setup { @hub = hubs(:wallonie) }

  test "l'icône est facultative et bornée à un pictogramme" do
    assert @hub.folders.new(name: "Sans icône").valid?
    assert @hub.folders.new(name: "Avec", icon: "🌱").valid?
    # Un emoji composé (drapeau, teint de peau) coûte plusieurs points de code —
    # la borne ne doit pas les refuser.
    assert @hub.folders.new(name: "Drapeau", icon: "🇧🇪").valid?
    refute @hub.folders.new(name: "Phrase", icon: "un dossier de clients").valid?
  end

  test "un dossier neuf se range en fin de rangée" do
    a = @hub.folders.create!(name: "Alpha")
    b = @hub.folders.create!(name: "Beta")
    assert_operator a.position, :<, b.position
    assert_equal [ a, b ], @hub.folders.ordered.to_a
  end

  test "les dossiers d'un autre hub ne pèsent pas sur la position" do
    autre = Hub.create!(name: "Catalogne", slug: "catalogne-#{SecureRandom.hex(4)}")
    autre.folders.create!(name: "Loin")
    autre.folders.create!(name: "Plus loin")

    premier = @hub.folders.create!(name: "Ici")
    assert_equal 0, premier.position
  end

  test "à position égale, le nom tranche — l'ordre d'avant la migration tient" do
    # Les dossiers créés AVANT la migration portent tous `position = 0` : le tri
    # secondaire par nom leur rend exactement leur ordre alphabétique d'avant.
    b = @hub.folders.create!(name: "Beta")
    a = @hub.folders.create!(name: "Alpha")
    [ a, b ].each { |f| f.update!(position: 0) }
    assert_equal [ a, b ], @hub.folders.ordered.to_a
  end
end

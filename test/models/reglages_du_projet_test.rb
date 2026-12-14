require "test_helper"

# La description ne s'ouvre dans l'éditeur de l'écran que s'il sait la relire
# et la renvoyer sans rien perdre : ses balises (`BALISES` de riche.ts), sans
# pièce jointe. Le reste (filet, surlignage, tableau, h5, exposant, span stylé
# de Lexxy) renvoie vers l'ancienne version, sinon un simple enregistrement la
# dépouillerait.
class ReglagesDuProjetTest < ActiveSupport::TestCase
  setup do
    @moi = users(:one)
    @hub = hubs(:wallonie)
    Current.set(user: @moi, hub: @hub) do
      @projet = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @moi)
    end
  end

  def editable?(html)
    @projet.update!(description: html)
    ReglagesDuProjet.new(@moi, @projet.reload).as_json.dig(:projet, :description_editable)
  end

  test "sans description, ou avec les balises de l'éditeur : modifiable à l'écran" do
    assert ReglagesDuProjet.new(@moi, @projet).as_json.dig(:projet, :description_editable)
    assert editable?("<p>Un <strong>verger</strong> <em>haute tige</em>, <a href=\"https://exemple.org\">le plan</a>.</p>")
    assert editable?("<h2>Étapes</h2><ul><li>Planter</li><li>Pailler</li></ul><blockquote>Note</blockquote>")
  end

  test "tableaux, surlignage, titres h5, exposants, filets et enveloppes de thème : l'éditeur les garde, modifiable à l'écran" do
    [
      "<p>Avant</p><hr><p>Après</p>",
      "<p>Un mot <mark>surligné</mark>.</p>",
      "<table><tr><td>Pommier</td></tr></table>",
      "<h5>Petit titre</h5>",
      "<p>CO<sub>2</sub> et m<sup>2</sup></p>",
      "<p><span style=\"color: red\">Rouge</span></p>"
    ].each { |html| assert editable?(html), html }
  end

  test "une vidéo ou un cadre intégré traversent l'éditeur comme des blocs gardés : la description s'édite, en jeton" do
    html = "<p>Avant</p><video src=\"https://exemple.org/v.mp4\"></video><p>Après</p>"
    assert editable?(html), html
    source = ReglagesDuProjet.new(@moi, @projet).as_json.dig(:projet, :description_source_html)
    assert_includes source, "<bloc-garde"
    assert_not_includes source, "<video"
  end

  test "une image que l'éditeur perdrait (adresse relative) : en lecture, la description reste lisible assainie" do
    html = "<p>Avant</p><img src=\"pomme.png\"><p>Après</p>"
    assert_not editable?(html), html
    assert_nil ReglagesDuProjet.new(@moi, @projet).as_json.dig(:projet, :description_source_html), html
    assert_not_nil ReglagesDuProjet.new(@moi, @projet).as_json.dig(:projet, :description_html), html
  end
end

require "test_helper"

# Deux boîtes qui refusaient de rétrécir sous leur contenu, trouvées par un audit
# à 390 px des écrans ajoutés pendant la boucle de parité.
#
#   • l'en-tête PARTAGÉ de lentille portait `flex-none` sur sa rangée d'actions.
#     `flex: none` fait prendre à la boîte la largeur naturelle de son contenu et
#     lui interdit de rétrécir : une rangée fournie — deux sélecteurs, deux
#     onglets, un champ — mesurait 706 px sur un écran de 390, et `flex-wrap`
#     n'avait jamais l'occasion d'enrouler. C'est la PAGE qui défilait de côté.
#   • la carte d'un fichier du coffre n'avait pas `min-w-0`. Un enfant de grille a
#     `min-width: auto` par défaut : la carte mesurait 403 px dans une cellule de
#     318.
#
# Le VRAI oracle est `scrollTo(200, 0)` puis `scrollX` dans un navigateur — c'est
# lui qui a trouvé les deux. Le banc système étant en panne (#518), ce test garde
# les deux classes qui portent la correction. C'est un proxy, et il est écrit
# comme tel : il ne prouve pas l'absence de débordement, il empêche le retour de
# ces deux causes-là.
class MobileShrinkGuardsTest < ActiveSupport::TestCase
  ENTETE = Rails.root.join("app/views/shared/_interface_header.html.erb")
  COFFRE = Rails.root.join("app/views/vaults/_screen.html.erb")

  test "la rangée d'actions de l'en-tête partagé peut rétrécir" do
    ligne = ENTETE.read.lines.find { |l| l.include?("actions %>") && l.include?("flex") }
    assert ligne, "la rangée d'actions a changé de forme — revérifier à 390 px"

    assert_includes ligne, "min-w-0",
      "sans `min-w-0`, la rangée se dimensionne sur son contenu et la page défile de côté"
    assert_not_includes ligne, "flex-none",
      "`flex: none` interdit de rétrécir : c'est exactement le défaut mesuré (706 px sur 390)"
  end

  test "la carte d'un élément du coffre peut rétrécir" do
    ligne = COFFRE.read.lines.find { |l| l.include?("item_card =") }
    assert ligne, "la carte a changé de forme — revérifier à 390 px"

    assert_includes ligne, "min-w-0",
      "enfant de grille sans `min-w-0` : 403 px dans une cellule de 318"
  end
end

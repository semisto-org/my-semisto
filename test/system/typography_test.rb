require "application_system_test_case"

# #878 — la serif EB Garamond quitte Terranova.
#
# Michael, 2026-08-24, sur les panneaux de My Bar : « le titre n'est pas assez
# visible et lisible. Avec cette font, n'utilise pas l'italique, qui n'est pas
# bien lisible. […] n'utilise plus cette font sur Terranova. » Portée confirmée :
# toute l'application.
#
# Ce n'était pas un accident mais une IDENTITÉ : `application.css` déclarait la
# serif comme la signature du design (« h3 italic is a motif »). La retirer est
# une décision, et ce test est ce qui l'empêche de revenir par une passe de
# parité avec le design — les artefacts de `docs/` ont été alignés pour la même
# raison.
#
# On vise la RÈGLE, pas une chaîne : un test qui asserterait un texte ne dirait
# rien de la fonte réellement appliquée. `getComputedStyle` sur des titres réels.
class TypographyTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Pépinière-école", kind: "circle",
                               creator: @user, access: "all_access")
    @project.project_memberships.find_or_create_by!(user: @user)
    sign_in_as @user
  end

  def familles_des_titres
    page.evaluate_script(<<~JS)
      Array.from(document.querySelectorAll('h1, h2, h3'))
        .filter(h => h.offsetParent !== null)
        .map(h => {
          const s = getComputedStyle(h)
          return { tag: h.tagName, family: s.fontFamily, style: s.fontStyle,
                   grand_titre: h.tagName === 'H1' && h.classList.contains('tn-titre-page'),
                   text: (h.textContent || '').trim().slice(0, 40) }
        })
    JS
  end

  # Redesign 2026-10-24 — Michael : « on garde la police serif pour le grand
  # titre, et Lato pour le reste ». Seul le h1 `.tn-titre-page` a droit à la
  # serif (romaine) ; tout autre titre reste en Lato, et rien n'est en italique.
  test "seul le grand titre de page est en serif, et aucun titre n'est en italique" do
    [ [ root_path(ancienne: 1), "accueil" ],
      [ project_path(@project), "projet" ],
      [ my_tasks_path(ancienne: 1), "mes tâches" ],
      [ my_bookmarks_path(ancienne: 1), "mes bookmarks" ],
      [ my_activity_path(ancienne: 1), "mon activité" ] ].each do |path, name|
      visit path
      titles = familles_des_titres
      assert_operator titles.size, :>=, 1, "#{name} : aucun titre visible — l'écran est-il rendu ?"
      titles.each do |t|
        unless t["grand_titre"]
          refute_match(/Garamond/i, t["family"],
            "#{name} : #{t["tag"]} « #{t["text"]} » est en serif (#{t["family"]}) sans être le grand titre")
        end
        assert_equal "normal", t["style"],
          "#{name} : #{t["tag"]} « #{t["text"]} » est encore en italique"
      end
    end
  end

  test "le titre d'un panneau de My Bar se lit : fonte d'interface, gras, sombre" do
    # C'est l'écran d'où part la demande.
    visit root_path(ancienne: 1)
    # #1350 — l'ouverture est `js_click` (même geste, plus la reprise et le garde
    # de hit-testing), et la lecture du style refait sa capture sous la reprise :
    # le panneau vient de s'ouvrir, c'est-à-dire de se rendre.
    js_click "[data-testid=tray-toggle-bookmarks]"
    assert_selector "[data-testid=tray-bookmarks] h3", wait: ATTENTE_SERVEUR
    statement = sur_le_noeud_vivant!("titre du panneau des favoris") do
      page.evaluate_script(<<~JS, find("[data-testid=tray-bookmarks] h3", match: :first))
        (() => {
          const s = getComputedStyle(arguments[0])
          return { family: s.fontFamily, style: s.fontStyle, weight: s.fontWeight }
        })()
      JS
    end
    refute_match(/Garamond/i, statement["family"], "le panneau reste en serif")
    assert_equal "normal", statement["style"], "le titre du panneau reste en italique"
    assert_operator statement["weight"].to_i, :>=, 600, "le titre du panneau doit être franc"
  end

  test "la serif n'est plus déclarée nulle part dans la feuille de style" do
    # Garde de source : la mesure ci-dessus ne verrait pas un token laissé en
    # place et réutilisé demain. Ici on interdit la déclaration elle-même.
    css = Rails.root.join("app/assets/tailwind/application.css").read
    refute_match(/--font-serif/, css, "le token serif est encore déclaré")
    refute_match(/font-family:[^;]*Garamond/i, css, "une règle applique encore la serif")

    Dir.glob(Rails.root.join("app/views/**/*.erb")).each do |f|
      refute_match(/font-serif/, File.read(f), "#{f} porte encore `font-serif`")
    end

    %w[application interface editor public].each do |layout|
      src = Rails.root.join("app/views/layouts/#{layout}.html.erb").read
      refute_match(/EB\+Garamond/, src, "#{layout} télécharge encore la serif")
    end
  end
end

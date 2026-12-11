require "application_system_test_case"

# LA LIGNE « Ajoutée par <avatar> Michael le 20 septembre 2026 », ET SON AXE.
#
# Michael, le 2026-09-20 : « le nom de l'utilisateur est décalé vers le haut par
# rapport à la phrase "Ajoutée par" ».
#
# La cause n'est pas une marge oubliée, c'est une règle de mise en page : le
# groupe avatar + nom est une boîte `inline-flex`, et une boîte inline-flex posée
# dans du texte s'aligne sur sa BASELINE — celle de son premier élément. Un
# avatar est une image, il n'a pas de baseline ; le navigateur prend alors le
# bord bas de la boîte. Comme cette boîte (`h-5`, 20 px) est plus haute que le
# texte qui l'entoure, tout le groupe remonte.
#
# POURQUOI CE BANC MESURE AU LIEU DE REGARDER : aucune assertion de DOM ne voit
# un décalage vertical. Les classes sont « correctes » des deux côtés du défaut,
# le texte est le bon, l'avatar est présent — et la ligne est de travers. Seule
# la géométrie rendue le dit.
#
# L'ORACLE est le CENTRE VERTICAL, pas le haut : les trois morceaux n'ont pas la
# même hauteur (l'avatar fait 20 px, le texte ~17 px), donc comparer leurs bords
# hauts serait faux même une fois la ligne droite. Ce qu'on veut, c'est qu'ils
# partagent un axe.
#
# Le libellé « Ajoutée par » et la date sont des NŒUDS DE TEXTE NUS — pas
# d'élément à mesurer. On passe par un `Range`, qui donne le rectangle d'un texte
# sans qu'on ait à poser un `<span>` de complaisance dans la vue : le banc
# s'adapte au balisage, ce n'est pas le balisage qui s'adapte au banc.
class TodoAjouteeParAlignementTest < ApplicationSystemTestCase
  # Le défaut mesuré avant correction : 2,5 px — nom à 226,0, libellé et date à
  # 223,5. Deux pixels laissent passer l'arrondi sub-pixel du rendu sans laisser
  # passer ce défaut-là. La marge est mince, et c'est voulu : un seuil confortable
  # rendrait ce banc muet sur exactement ce que Michael a vu à l'écran.
  TOLERANCE = 2.0

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @project = Project.create!(hub: @hub, name: "Verger", kind: "circle", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @user).root_recording
    @liste = Recording.compose!(bucket: @project, creator: @user, parent: @todoset,
                                recordable: Todolist.new, title: "Semis")
    @todo = Recording.compose!(bucket: @project, creator: @user, parent: @liste,
                               recordable: Todo.new, title: "Réserver un lieu pour la mise au vert")
    sign_in_as @user
  end

  test "« Ajoutée par », le nom et la date partagent le même axe vertical" do
    visit todo_path(@todo, ancienne: 1)
    assert_selector "[data-testid=todo-title]", text: "Réserver un lieu", wait: ATTENTE_SERVEUR

    mesures = page.evaluate_script(<<~JS)
      (() => {
        // La ligne : le span qui contient le nom du créateur, et ses voisins de texte.
        const nom = Array.from(document.querySelectorAll("span.font-semibold"))
          .find((n) => n.textContent.trim() === #{@user.display_name.to_json});
        if (!nom) return { erreur: "nom introuvable" };

        const ligne = nom.closest("span.inline-flex")?.parentElement;
        if (!ligne) return { erreur: "ligne introuvable" };

        // Le rectangle d'un nœud de texte nu, via un Range.
        const rectTexte = (node) => {
          const r = document.createRange();
          r.selectNodeContents(node);
          const box = r.getBoundingClientRect();
          return box.height > 0 ? box : null;
        };

        const textes = Array.from(ligne.childNodes)
          .filter((n) => n.nodeType === Node.TEXT_NODE && n.textContent.trim().length > 0)
          .map(rectTexte)
          .filter(Boolean);
        if (textes.length < 2) return { erreur: "il faut le libellé ET la date, trouvés: " + textes.length };

        const centre = (b) => b.top + b.height / 2;
        const boxNom = nom.getBoundingClientRect();

        return {
          nom: centre(boxNom),
          libelle: centre(textes[0]),
          date: centre(textes[textes.length - 1]),
        };
      })()
    JS

    assert_nil mesures["erreur"], "la sonde n'a pas trouvé ce qu'elle mesure : #{mesures["erreur"]}"

    ecart_libelle = (mesures["nom"] - mesures["libelle"]).abs
    ecart_date = (mesures["nom"] - mesures["date"]).abs

    puts format("  axe de la ligne — nom %.1f · « Ajoutée par » %.1f (écart %.1f) · date %.1f (écart %.1f)",
                mesures["nom"], mesures["libelle"], ecart_libelle, mesures["date"], ecart_date)

    assert_operator ecart_libelle, :<=, TOLERANCE,
      "le nom est décalé de #{ecart_libelle.round(1)} px par rapport à « Ajoutée par » — " \
      "la ligne n'est pas droite (c'est le défaut signalé le 2026-09-20)"
    assert_operator ecart_date, :<=, TOLERANCE,
      "le nom est décalé de #{ecart_date.round(1)} px par rapport à la date"
  end
end

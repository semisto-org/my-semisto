require "test_helper"

# ── #1190 — `data-controller` EST UNE LISTE DE MOTS, DONC UN TEST ────────────
#
# Cinq bancs Conceptio sont tombés d'un coup le jour où #752 a posé un second
# contrôleur sur l'élément racine de l'éditeur (`data-controller="concept-canvas
# surveying"`). Rien de l'application n'était cassé : ce sont les SONDES qui
# cherchaient cet élément par ÉGALITÉ STRICTE, laquelle cesse de matcher dès
# qu'un deuxième mot entre dans l'attribut. Le symptôme — « le contrôleur du
# canvas n'a jamais démarré » — accusait l'application pendant que le défaut
# était dans la question posée. Un rouge qui ment coûte plus cher qu'un rouge.
#
# La forme correcte existe en CSS depuis toujours : `~=` (« l'un des mots de la
# liste »), celle qu'emploient déjà `tray_controller.js` et
# `vault_keep_open_controller.js` côté application.
#
# ── #1198 — LA GARDE N'EST PLUS NOMINATIVE, ELLE EST GÉNÉRALE ────────────────
#
# #1190 n'avait gardé que `concept-canvas`, et l'écrivait : « la même faute dort
# ailleurs — une quinzaine de sondes cherchent `[data-controller=disclosure]`
# alors que des vues portent "agenda-current disclosure" ou "meeting-notes
# disclosure" ». Le comptage de #1198 l'a confirmé : 26 fichiers de `test/`
# portaient encore la forme stricte, dont Academio (5 fichiers autour de
# `disclosure`), les Réunions, les To-dos, les cartes et le paiement public.
#
# Une garde nominative demande qu'on pense à l'étendre à chaque nouveau
# contrôleur ; personne n'y pense. La règle est donc désormais posée sur la
# FORME, pas sur un nom : dans `test/`, un sélecteur `data-controller` se lit
# `~=`, quel que soit le contrôleur. Le coût de la règle générale est nul (sur
# un élément à un seul contrôleur, `~=` et `=` matchent pareil) et son bénéfice
# est de ne jamais se périmer.
#
# CE QU'ELLE N'ATTRAPE PAS, et c'est assumé : l'égalité stricte écrite en Ruby
# (`assert_equal "toast", noeud["data-controller"]`). Elle n'a pas de forme
# reconnaissable sans analyser le code ; les trois occurrences trouvées en
# #1198 ont été converties à la main en `assert_includes …split`.
class SelecteursDeControleurTest < ActiveSupport::TestCase
  # L'égalité stricte, quel que soit le contrôleur visé : `[data-controller=x]`,
  # `[data-controller="x"]`, `[data-controller='x']`, et la forme `?` de
  # `assert_select`. Le `~=` passe — c'est la forme demandée. `[data-controller]`
  # seul (présence) passe aussi : il ne nomme aucun contrôleur.
  EGALITE_STRICTE = /\[\s*data-controller\s*=/

  # Le même piège hors sélecteur CSS : l'attribut cherché comme CHAÎNE dans le
  # HTML rendu (`assert_match 'data-controller="hill-pager"', response.body`).
  EGALITE_EN_CHAINE = /data-controller\s*=\s*\\?["'][a-z]/

  test "aucune sonde ne cherche un contrôleur Stimulus par égalité stricte" do
    assert_empty fautifs(EGALITE_STRICTE), <<~MSG
      Un élément peut porter PLUSIEURS contrôleurs Stimulus (« concept-canvas
      surveying » depuis #752, « agenda-current disclosure », « todo-drag
      todolist-drag »…). `data-controller` est une LISTE DE MOTS : un sélecteur
      d'égalité stricte cesse de trouver l'élément dès qu'un second contrôleur
      s'y pose, et la sonde accuse alors l'application à tort (#1190, #1198).

      Écrire `[data-controller~="x"]`. Pour deux contrôleurs sur le même nœud,
      deux clauses : `[data-controller~="a"][data-controller~="b"]` — un `~=`
      dont la valeur contient une espace ne matche jamais rien.

      #{fautifs(EGALITE_STRICTE).join("\n")}
    MSG
  end

  test "aucune sonde ne cherche un contrôleur dans le HTML rendu comme une chaîne" do
    assert_empty fautifs(EGALITE_EN_CHAINE), <<~MSG
      Chercher `data-controller="x"` dans `response.body` est la même faute d'un
      cran plus bas : la chaîne ne survit ni à un second contrôleur, ni à un
      changement d'ordre d'écriture dans la vue. Passer par le DOM et `~=`
      (`assert_select "[data-controller~=x]"`).

      #{fautifs(EGALITE_EN_CHAINE).join("\n")}
    MSG
  end

  # Le test ci-dessus ne vaut que s'il sait reconnaître la faute : on le vérifie
  # sur des littéraux, sans toucher au disque.
  test "la règle distingue l'égalité stricte de la liste de mots" do
    assert_match EGALITE_STRICTE, %q{document.querySelector('[data-controller=concept-canvas]')}
    assert_match EGALITE_STRICTE, %q{document.querySelector('[data-controller="disclosure"]')}
    assert_match EGALITE_STRICTE, %q(assert_select "[data-controller=?]", "subtask-rows")
    refute_match EGALITE_STRICTE, %q{document.querySelector('[data-controller~=concept-canvas]')}
    refute_match EGALITE_STRICTE, %q{document.querySelector('[data-controller~="disclosure"]')}
    refute_match EGALITE_STRICTE, %q{bouton.closest('[data-controller]')}

    assert_match EGALITE_EN_CHAINE, %q(assert_match "data-controller=\"hill-pager\"", response.body)
    refute_match EGALITE_EN_CHAINE, %q(assert_select "[data-controller~=hill-pager]")
  end

  # Et la règle ne vaut que si des éléments portent bien plusieurs contrôleurs :
  # c'est CE fait des vues qui rend l'égalité stricte fausse. Trois vues, trois
  # familles distinctes — Conceptio (#1190), les To-dos, Academio.
  test "des éléments de l'application portent bien plusieurs contrôleurs" do
    {
      "app/views/projects/conception_editors/show.html.erb" => "concept-canvas",
      "app/views/todosets/_lists.html.erb" => "todolist-drag"
    }.each do |vue, controleur|
      chemin = Rails.root.join(vue)
      next assert(false, "#{vue} a disparu — relire cette garde") unless chemin.exist?

      attribut = chemin.read[/data-controller="([^"]*\b#{Regexp.escape(controleur)}\b[^"]*)"/, 1]
      assert attribut, "#{vue} : l'élément portant #{controleur} a perdu son data-controller"
      assert_includes attribut.split, controleur
      assert_operator attribut.split.size, :>, 1,
                      "si #{controleur} redevient seul sur son élément, cette garde reste vraie — mais la relire"
    end
  end

  private
    # Ce fichier-ci CITE les formes interdites pour les reconnaître : il s'exclut.
    def fautifs(regle)
      (Dir[Rails.root.join("test/**/*.rb")] - [ __FILE__ ]).flat_map do |chemin|
        File.readlines(chemin).each_with_index.filter_map do |ligne, i|
          "#{Pathname.new(chemin).relative_path_from(Rails.root)}:#{i + 1} — #{ligne.strip}" if ligne.match?(regle)
        end
      end
    end
end

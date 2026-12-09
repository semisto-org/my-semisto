require "test_helper"

# « Mes notes » — le bloc-notes de la barre du bas (parité Basecamp, 2026-08-17).
#
# Chez eux, cliquer « My Notes » ouvre DIRECTEMENT l'éditeur : un pad unique,
# privé, auto-sauvegardé pendant la frappe, qu'on retrouve tel quel à chaque
# ouverture. Pas de liste, pas de titre, pas de bouton Enregistrer.
class NotesWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
  end

  test "le panneau ancré est l'éditeur lui-même, barre complète en tête" do
    get my_notes_tray_path
    assert_response :success

    assert_select "turbo-frame#tray-notes" do
      assert_select "[data-testid=notes-pad-toolbar]", 1
      assert_select "lexxy-editor[toolbar=notes_pad_toolbar]", 1
      # La barre COMPLÈTE de leur pad : téléversements, styles, titres,
      # surligneur, lien, blocs, listes (dont les tâches), tableau, filet,
      # annuler/refaire.
      %w[image attach bold italic strike heading highlight link quote code
         bullet-list number-list check-list table divider undo redo].each do |bouton|
        assert_select "[data-testid=pad-format-#{bouton}]", 1, "le bouton « #{bouton} » manque à la barre"
      end
      # Pas de « Voir tout » : le pad EST la chose, il n'y a rien d'autre à voir.
      assert_select "[data-testid=tray-see-all]", 0
    end
  end

  test "l'auto-save écrit le pad, et on le retrouve à l'ouverture suivante" do
    patch my_notes_path, params: { note: { body: "<p>Consoude, <strong>sureau</strong></p>" } }
    assert_response :no_content

    pad = Note.pad_for(@user, @hub)
    assert_includes pad.body.to_s, "sureau"

    # La frappe suivante ÉCRASE (c'est un pad, pas un journal) — et il n'existe
    # toujours qu'un seul pad pour ce (user, hub).
    assert_no_difference -> { Note.count } do
      patch my_notes_path, params: { note: { body: "<p>Plan de la pépinière</p>" } }
    end
    assert_includes pad.reload.body.to_s, "pépinière"
    assert_not_includes pad.body.to_s, "sureau"

    get my_notes_tray_path
    assert_select "lexxy-editor[value*=?]", "pépinière"
  end

  test "le pad est privé : à chacun le sien, hub par hub" do
    patch my_notes_path, params: { note: { body: "<p>Mes semis</p>" } }

    autre = users(:two)
    sign_in_as autre
    post switch_hub_path(@hub)
    get my_notes_tray_path
    assert_response :success
    assert_no_match "Mes semis", response.body

    patch my_notes_path, params: { note: { body: "<p>Les siens</p>" } }
    assert_not_equal Note.pad_for(@user, @hub).id, Note.pad_for(autre, @hub).id
    assert_includes Note.pad_for(@user, @hub).body.to_s, "semis"
  end

  test "le bouton « Liste de tâches » parle la commande que le contrôleur enregistre" do
    get my_notes_tray_path

    # Le triangle complet : le libellé français (le design fait foi), la
    # commande `insertCheckList` (celle que notes_checklist_controller.js
    # enregistre sur l'éditeur — le bundle Lexxy ne la fournit pas), et le nom
    # `check-list` (l'adresse du bouton pour l'état enfoncé).
    assert_select "[data-testid=pad-format-check-list][data-command=insertCheckList][name=check-list][title=?]",
                  "Liste de tâches", 1
  end

  test "les tâches gardent leurs cases : cocher, enregistrer, rouvrir — l'état est là" do
    # Le HTML que Lexical sérialise pour une liste de tâches : le marqueur
    # `__lexicallisttype` sur le ul, `role`/`aria-checked` sur chaque li — c'est
    # dans CES attributs que vit l'état coché.
    corps = %(<ul __lexicallisttype="check">) +
            %(<li role="checkbox" tabindex="-1" aria-checked="true">Semer les fèves</li>) +
            %(<li role="checkbox" tabindex="-1" aria-checked="false">Pailler les planches</li></ul>)

    patch my_notes_path, params: { note: { body: corps } }
    assert_response :no_content

    # À la réouverture, l'éditeur relit la valeur brute : l'état coché doit y
    # être, attribut par attribut — c'est lui que l'import DOM de Lexical lit.
    get my_notes_tray_path
    assert_select "lexxy-editor[value*=?]", %(__lexicallisttype="check")
    assert_select "lexxy-editor[value*=?]", %(aria-checked="true")
    assert_select "lexxy-editor[value*=?]", %(aria-checked="false")
  end

  test "le sanitizer ActionText laisse passer les attributs des cases au rendu" do
    corps = %(<ul __lexicallisttype="check">) +
            %(<li role="checkbox" tabindex="-1" aria-checked="true">Bouturer le cassis</li></ul>)
    patch my_notes_path, params: { note: { body: corps } }

    # `to_s` traverse le VRAI pipeline de rendu ActionText (layout + sanitize) :
    # si la liste blanche ne connaît pas ces attributs, ils tombent ici.
    rendu = Note.pad_for(@user, @hub).body.to_s
    assert_includes rendu, %(role="checkbox")
    assert_includes rendu, %(aria-checked="true")
    assert_includes rendu, %(__lexicallisttype="check")
  end

  test "la page pleine /my/notes vit en React ; ?ancienne=1 garde la page v1" do
    get my_notes_path
    assert_redirected_to "/app/notes"
    get my_notes_path(tab: 12)
    assert_redirected_to "/app/notes?tab=12"
    get my_notes_path(tab: "x\"><script>")
    assert_redirected_to "/app/notes"
  end

  test "la page v1 (?ancienne=1) rend le même pad (repli du raccourci clavier)" do
    patch my_notes_path, params: { note: { body: "<p>Greffes d'automne</p>" } }

    get my_notes_path(ancienne: 1)
    assert_response :success
    assert_select "[data-testid=notes-pad]", 1
    assert_select "lexxy-editor[value*=?]", "automne"
  end
end

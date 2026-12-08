require "test_helper"

# Le composer de chat, comparé au leur le 2026-08-01.
#
# Leur éditeur porte `data-behavior="… rich_text_editor submit_on_control_enter …"` :
# Entrée fait un retour à la ligne, ⌘/Ctrl+Entrée envoie. Le nôtre était un
# `input type="text"`, qui AVALE le retour à la ligne — mesuré dans la page :
# « ligne 1\nligne 2 » y devenait « ligne 1ligne 2 ». Écrire un message de chat
# sur deux lignes était donc impossible, et pas seulement mal rendu.
#
# La chaîne ne tient que si ses TROIS maillons tiennent : le champ accepte le
# retour, l'affichage le conserve, et le formulaire d'édition ne l'aplatit pas en
# revenant corriger une faute.
class ChatMultilineTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @campfire = @project.install_tool!(kind: "campfire", name: "Salon", creator: @user).root_recording
  end

  # 1. Le champ. Un `input` ne peut PAS porter de retour à la ligne : le
  #    navigateur le retire à la saisie comme au collage.
  #
  #    #597 — ce n'est plus une zone de texte mais un `<lexxy-editor>`, l'éditeur
  #    riche de Basecamp (relevé de leur DOM le 2026-08-03). Le grief que ce test
  #    défend n'a pas changé — un message de chat doit pouvoir tenir sur deux
  #    lignes — mais l'élément qui le rend possible, oui : c'est désormais un
  #    `contenteditable` multi-lignes. L'assertion qui compte reste la seconde :
  #    surtout PAS un `input`.
  test "le composer est un champ multi-lignes, seul capable de porter un retour à la ligne" do
    get messagerie_salon_path(@campfire)
    assert_response :success

    assert_select "form lexxy-editor[name=?]", "campfire_line[rich_body]", 1,
      "avec un input type=text, « ligne 1⏎ligne 2 » est saisi comme « ligne 1ligne 2 »"
    assert_select "form input[type=text][name=?]", "campfire_line[body]", 0
    assert_select "form textarea[name=?]", "campfire_line[body]", 0,
      "le corps du composer s'écrit maintenant dans `rich_body` ; `body` reste la voie des chatbots"
  end

  # 2. L'envoi. Entrée envoie, comme Slack (Michael, 2026-10-06) ; Maj+Entrée va
  #    à la ligne, ⌘/Ctrl+Entrée envoie toujours. Le câblage est en CAPTURE :
  #    en bulle, Lexical aurait déjà inséré le paragraphe. Sans lui le champ
  #    n'a plus AUCUN moyen d'envoyer au clavier.
  test "Entrée envoie, branché en capture" do
    get messagerie_salon_path(@campfire)

    assert_select "form lexxy-editor[name=?][data-action*=?]",
      "campfire_line[rich_body]", "keydown->chat-composer#submitOnEnter:capture", 1
  end

  # 3. L'affichage. Le corps est stocké tel quel et rendu échappé : sans
  #    `whitespace-pre-wrap`, HTML recolle les lignes.
  test "les retours à la ligne survivent à l'affichage" do
    post campfire_campfire_lines_path(@campfire),
         params: { campfire_line: { body: "Deux choses :\n- la serre\n- le paillage" } }

    ligne = @campfire.recordable.lines.last
    assert_equal "Deux choses :\n- la serre\n- le paillage", ligne.body,
      "rien ne doit normaliser le corps entre le formulaire et la base"

    get messagerie_salon_path(@campfire)
    # La règle n'a pas changé — les trois lignes restent trois lignes — mais elle
    # est portée depuis C6 par les <br> de `chat_body` et non plus par
    # `whitespace-pre-wrap` : garder les deux les rendait en double.
    assert_select "[data-testid=campfire-line-body]" do |noeuds|
      corps = noeuds.find { |n| n.text.include?("la serre") }
      assert corps, "la ligne postée doit être rendue"
      assert_equal 2, corps.css("br").size,
        "trois lignes = deux sauts ; sans eux elles s'afficheraient en une seule"
      assert_not_includes corps["class"].to_s, "whitespace-pre-wrap",
        "avec les <br> ET la classe, chaque retour est rendu deux fois"
    end
  end

  # 4. L'édition. Rouvrir un message pour corriger une faute ne doit pas en
  #    détruire la mise en forme — c'est le maillon qu'on oublie, parce qu'il est
  #    caché dans le menu ···.
  #
  #    #597 — le formulaire d'édition porte le MÊME éditeur riche que le composer.
  #    Une ligne ancienne s'y pré-remplit paragraphe par paragraphe : c'est ce
  #    découpage qui garde ses retours, là où une chaîne nue livrée à un éditeur
  #    HTML les aurait recollés.
  test "corriger un message multi-lignes n'aplatit pas ses retours" do
    post campfire_campfire_lines_path(@campfire),
         params: { campfire_line: { body: "Premier point\nSecond point" } }
    ligne = @campfire.recordable.lines.last

    get messagerie_salon_path(@campfire)
    champ = css_select("[data-testid=campfire-line-edit-form] lexxy-editor[name='campfire_line[rich_body]']").first
    assert champ, "sans éditeur dans le formulaire d'édition, on ne peut plus corriger une ligne"
    assert_equal "<p>Premier point</p><p>Second point</p>", champ["value"],
      "un pré-remplissage en une seule chaîne rendrait « Premier pointSecond point » au premier enregistrement"

    patch campfire_campfire_line_path(@campfire, ligne),
          params: { campfire_line: { rich_body: "<p>Premier point corrigé</p><p>Second point</p>" } }
    ligne.reload
    assert_equal "<p>Premier point corrigé</p><p>Second point</p>", ligne.rich_body.body.to_html
    assert_equal "Premier point corrigé\n\nSecond point", ligne.body,
      "le miroir plain reste ce que lisent Nova, la recherche et l'API"
  end

  # 5. La flèche haut modifie sa dernière ligne — relevé sur leur éditeur
  #    (`keydown.up->chat--room#editLastLine`). Le repère vit sur le menu ···,
  #    qui n'existe que sur ses PROPRES lignes : la règle « on ne modifie que ce
  #    qu'on a écrit » n'est donc pas réécrite une deuxième fois côté JS.
  test "la flèche haut est câblée, et ne désigne que ses propres lignes" do
    post campfire_campfire_lines_path(@campfire), params: { campfire_line: { body: "À moi" } }

    get messagerie_salon_path(@campfire)
    assert_select "form lexxy-editor[data-action*=?]", "chat-composer#editLastLine", 1

    assert_select "[data-own-line]", 1
    assert_select "[data-testid=campfire-line-menu][data-own-line]", 1,
      "le repère doit vivre sur le menu ···, pas sur la ligne : c'est lui qui porte déjà la règle"
  end

  test "la ligne de quelqu'un d'autre ne porte pas le repère" do
    autre = users(:two)
    @campfire.recordable.lines.create!(creator: autre, body: "Pas à moi")

    get messagerie_salon_path(@campfire)
    assert_select "[data-own-line]", 0,
      "sans cette règle, la flèche haut ouvrirait le formulaire d'édition d'un message qui n'est pas le sien"
  end
end

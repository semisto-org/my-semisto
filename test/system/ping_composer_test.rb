require "application_system_test_case"

# ISC-65 — le composer de ping en conditions réelles : le sélecteur d'emoji
# insère vraiment dans le champ, et les @mentions sont surlignées à l'écran.
#
# Ce test existe parce qu'une passe visuelle a rattrapé ce que les assertions de
# rendu ne voyaient pas : un commentaire ERB mal échappé s'imprimait en clair
# dans le composer alors que tous les `assert_select` passaient.
class PingComposerTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @other = users(:two)
    @other.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @other, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @other ])
    @conversation.ping_messages.create!(creator: @other, body: "@Michael tu passes jeudi ?")
  end

  # Le contenu SAISI de l'éditeur, sans ce que la pièce des @mentions rend à
  # côté : `.text` sur l'élément embarquerait le gabarit du prompt.
  def contenu_du_composer
    page.evaluate_script(<<~JS).to_s.strip
      document.querySelector("[data-testid=ping-composer-field] [contenteditable]").textContent
    JS
  end

  # On tape par `insertText`, comme le fait l'application : Lexical tient son
  # état sur `beforeinput`. Réécrire le DOM à la main insérerait bien les
  # caractères mais laisserait l'éditeur désynchronisé — et le test mesurerait
  # alors un DOM que l'éditeur ne reconnaît pas.
  #
  # #1198 — CE GESTE VIT DÉSORMAIS DANS LE BANC PARTAGÉ. La copie locale posait
  # le focus et tirait un coup unique d'`insertText`, sans jamais poser de plage
  # ni vérifier que Lexical avait accepté l'écriture. Or `execCommand` agit sur
  # la SÉLECTION : sans plage dans le `[contenteditable]`, il ne fait rien et
  # rend `false` en silence — d'où le `Expected: "à jeudi" / Actual: ""` de
  # l'issue. `saisir_dans_lediteur!` pose la plage, écrit, et prouve sur `value`.
  def taper_dans_le_composer(texte)
    saisir_dans_lediteur!("[data-testid=ping-composer-field]", texte)
  end

  test "the emoji picker inserts into the composer" do
    sign_in_as @user
    visit messagerie_ping_path(@conversation)

    # #865 — le composer a migré vers Lexxy (#597) : le champ s'appelle
    # `ping_message[rich_body]` et se pilote par son `contenteditable`.
    # `ping_message[body]` survit ailleurs (la réponse rapide) — autre surface.
    taper_dans_le_composer("à jeudi ")
    # #1094 — `assert_equal … contenu_du_composer` LISAIT LE DOM UNE FOIS.
    # `execCommand` rend la main avant que Lexical n'ait reconstruit son arbre :
    # sous charge, la lecture tombait dans cette fenêtre et le banc rougissait
    # sur un composer parfaitement rempli. `assert_eventually` ré-interroge
    # jusqu'au seuil partagé et rejoue l'échec avec le diff de Minitest.
    assert_eventually("à jeudi") { contenu_du_composer }

    # #1042 — CAUSE NOMMÉE : clic synthétique perdu + seuil trop court. Le
    # relevé du 2026-09-02 (passe 1) disait « expected to find visible css
    # [emoji-panel] … Also found "" » : le panneau était dans le DOM, jamais
    # découvert — le clic ne l'avait pas atteint. `js_click` est la parade déjà
    # établie du banc pour cette perte (cf. application_system_test_case.rb), et
    # il vérifie en plus que rien ne recouvre la cible.
    js_click "[data-testid=emoji-toggle]"
    assert_selector "[data-testid=emoji-panel]", visible: true
    # Ciblé par le texte du bouton : un attribut CSS contenant un emoji est un
    # piège d'encodage inutile ici.
    #
    # #1094 — et par `js_click`, comme le déclencheur au-dessus. Ce `.click`-ci
    # était resté parce que `js_click` ne prenait qu'un sélecteur CSS ; il prend
    # désormais les mêmes arguments que `find`. Un clic sur deux se perd sous
    # plusieurs Chrome headless (#1073), et un emoji jamais inséré accuse
    # l'insertion.
    js_click "[data-testid=emoji-panel] button", text: "🎉"

    # …et la lecture du contenu ré-interroge, pour la même raison qu'au-dessus :
    # l'insertion passe par Lexical, qui reconstruit son arbre en différé.
    assert_eventually("à jeudi 🎉") { contenu_du_composer }
    assert_no_selector "[data-testid=emoji-panel]", visible: true # se referme après insertion
  end

  test "a mention is visibly highlighted in the thread" do
    sign_in_as @user
    visit messagerie_ping_path(@conversation)

    # Une @mention résolue est un LIEN vers la fiche de la personne
    # (`ChatFormattingHelper#mention_link_html`), au même surlignage.
    assert_selector "a[data-testid=mention-link].text-brand-700", text: "@Michael"
  end

  # Le composer ne doit rien laisser fuir de son propre balisage : garde-fou
  # contre la régression exacte qu'on vient de corriger.
  test "the composer renders no raw ERB" do
    sign_in_as @user
    visit messagerie_ping_path(@conversation)

    assert_no_text "<%"
    assert_no_text "render \"shared/emoji_picker\""
  end

  test "the composer is usable on mobile" do
    sign_in_as @user
    resize_to_mobile if respond_to?(:resize_to_mobile)
    visit messagerie_ping_path(@conversation)

    assert_selector "[data-testid=ping-composer-field]"
    assert_selector "[data-testid=emoji-toggle]"
    take_screenshot
  end
end

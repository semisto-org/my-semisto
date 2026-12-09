require "application_system_test_case"

# #890 — Michael, 2026-08-24 : « je vois un lien "Couverture" dans le menu ··· du
# chat, mais quand je clique il y a juste la page qui recharge. Je ne sais pas à
# quoi ça sert. »
#
# Ce n'était pas un lien mort. C'était le SUBMIT d'un formulaire en DEUX temps :
# `submit_tag t("ui.ping_set_cover")` rend sa valeur comme libellé, si bien que
# « Couverture » se lisait comme une action à part entière alors qu'il fallait
# d'abord « Choisir une image ». Cliqué seul, il postait un fichier vide,
# `PingsController#update` n'attachait rien, et redirigeait : rechargement à
# l'identique.
#
# Ce fichier garde la RÈGLE plutôt que la correction : **une entrée du menu ···
# doit produire un effet observable**. C'est elle qui empêche le défaut de
# revenir sous une autre forme.
#
# Note de périmètre : l'issue désignait `campfires/show.html.erb`. Le menu ··· du
# campfire ne porte AUCUNE entrée de couverture — les deux seules y sont des
# liens vers d'autres pages. L'entrée fautive vit dans le ··· du PING.
class PingMenuTest < ApplicationSystemTestCase
  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = users(:two)
    @autre.update!(full_name: "Marie Dupont")
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    # Un ping de GROUPE : c'est la seule surface où le bloc « renommer +
    # couverture » se rend (`if @conversation.group?`).
    @conversation = PingConversation.create!(hub: @hub, name: "Chantier de septembre")
    @conversation.add_participant!(@user)
    @conversation.add_participant!(@autre)
    # Une TROISIÈME personne du hub, hors de la conversation : sans elle,
    # `@other_members` est vide et le bloc « Ajouter quelqu'un » ne se rend
    # même pas — le test mesurerait alors l'absence du formulaire, pas l'état
    # de son bouton.
    @tiers = User.create!(email_address: "tiers@example.com", password: "password", full_name: "Claire Martin")
    Membership.find_or_create_by!(user: @tiers, hub: @hub) { |m| m.role = "member" }
    sign_in_as @user
  end

  def ouvrir_le_menu!
    visit messagerie_ping_path(@conversation)
    # #1350 — c'est `js_click` : il amène l'élément à l'écran, vérifie que c'est
    # bien lui qui reçoit les clics là (#1073), et refait la capture si le nœud
    # meurt entre-temps (#1344).
    js_click "[data-testid=overflow-trigger]", match: :first
    assert_selector "[data-testid=overflow-panel]", visible: true, wait: ATTENTE_SERVEUR
  end

  test "le menu ··· ne porte plus de bouton « Couverture » à cliquer dans le vide" do
    ouvrir_le_menu!
    # Le formulaire EXISTE — la fonction est conservée, c'est le clic orphelin
    # qui disparaît. Asserter les deux ensemble distingue « geste réparé » de
    # « fonction supprimée ».
    assert_selector "[data-testid=ping-cover-form]", visible: :all
    assert_no_button "Couverture"
    assert_no_selector "[data-testid=ping-cover-form] input[type=submit]", visible: :all
  end

  test "l'écran dit à quoi sert une couverture" do
    ouvrir_le_menu!
    assert_text I18n.t("ui.ping_cover_hint")
  end

  test "choisir une image APPLIQUE la couverture, en un seul geste" do
    ouvrir_le_menu!
    refute @conversation.cover.attached?, "décor : pas de couverture au départ"

    fichier = Rails.root.join("test/fixtures/files/avatar.png")
    skip "pas de fixture d'image disponible" unless File.exist?(fichier)
    find("[data-testid=ping-cover-input]", visible: :all).attach_file(fichier)

    # Aucun second clic : le changement de fichier soumet. L'oracle est en base,
    # pas à l'écran — c'est l'attachement qui est le geste.
    assert_selector "[data-testid=ping-cover-form]", visible: :all, wait: 10
    Timeout.timeout(10) { sleep 0.1 until @conversation.reload.cover.attached? }
    assert @conversation.reload.cover.attached?, "choisir l'image doit l'appliquer"
  end

  test "« Ajouter » reste inerte tant que personne n'est choisi" do
    # Deuxième entrée sans effet observable trouvée dans le même menu : le choix
    # vide postait `user_id=""`, `pingable_users.find(nil)` levait, et le geste
    # rendait un 404 — un refus déguisé en page cassée.
    ouvrir_le_menu!
    bouton = find("[data-testid=ping-add-submit]", visible: :all)
    assert bouton.disabled?, "un bouton qui ne peut RIEN faire ne doit pas être cliquable"
  end
end

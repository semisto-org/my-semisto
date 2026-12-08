require "application_system_test_case"

# Michael, 2026-11-26 : « je commence à écrire un message et puis je dois
# vérifier quelque chose sur My Semisto, alors je ferme la messagerie, je
# trouve mon info et puis je reviens à la messagerie, mais mon message en cours
# d'écriture a disparu. Je veux qu'il soit conservé quand je ferme la
# messagerie. »
#
# Le brouillon est gardé dans le navigateur, par personne et par conversation
# (`chat_composer#memorize`, clé `messaging_draft_key`), et s'efface à l'envoi.
class MessagingDraftTest < ApplicationSystemTestCase
  CHAMP = "[data-testid=ping-composer-field]".freeze

  setup do
    @user = users(:one)
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @autre = users(:two)
    Membership.find_or_create_by!(user: @autre, hub: @hub) { |m| m.role = "member" }
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @user, @autre ])
    sign_in_as @user
  end

  def champ_texte = find("#{CHAMP} [contenteditable]", visible: :all).text

  test "le message en cours revient quand on rouvre la conversation, et s'efface à l'envoi" do
    visit messagerie_ping_path(@conversation)
    saisir_dans_lediteur!(CHAMP, "je vérifie la date et je reviens")

    # On quitte la Messagerie pour aller voir autre chose…
    visit root_path
    # … puis on revient : le brouillon est là, et « Envoyer » est actif.
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)
    assert patienter_jusqua(ATTENTE_SERVEUR) { champ_texte.include?("je vérifie la date et je reviens") },
           "le brouillon devait revenir dans le champ"
    assert_selector "[data-testid=ping-send]:not([disabled])"

    # L'envoi efface le brouillon : on revient, le champ est vide.
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)
    assert patienter_jusqua(ATTENTE_SERVEUR) { champ_texte.include?("je vérifie la date et je reviens") }
    find("[data-testid=ping-send]").click
    assert_selector "[data-testid=ping-message]", text: "je vérifie la date et je reviens"

    visit root_path
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)
    assert_equal "", champ_texte.strip
    assert_equal 1, @conversation.ping_messages.count
  end

  test "dans la Messagerie aussi : on ferme, on revient, le brouillon est là" do
    visit messagerie_ping_path(@conversation)
    saisir_dans_lediteur!(CHAMP, "à reprendre plus tard")

    visit root_path
    visit messagerie_ping_path(@conversation)
    editeur_pret!(CHAMP)
    assert patienter_jusqua(ATTENTE_SERVEUR) { champ_texte.include?("à reprendre plus tard") },
           "le brouillon devait revenir dans la Messagerie"
  end
end

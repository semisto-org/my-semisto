require "application_system_test_case"

# #868 — LE TEMPS RÉEL D'UN PING, À DEUX SESSIONS.
#
# Ce que l'intégration ne peut pas prouver : qu'un message écrit par quelqu'un
# d'autre ARRIVE, sans rechargement. Depuis le 2026-10-05, une conversation se
# lit dans la Messagerie (le panneau de la barre latérale a été retiré avec les
# pings) : c'est donc là qu'on regarde, et c'est de là qu'on écrit.
#
# LA LEÇON QUI A FAILLI PASSER INAPERÇUE, et qui dicte la forme de ce fichier :
# un abonnement Turbo vaut pour le DOCUMENT ENTIER, pas pour l'élément qui le
# porte. Une première version de ce test ouvrait le panneau DEPUIS `/pings/:id`
# — et restait verte même en retirant le `turbo_stream_from` du panneau, parce
# que l'abonnement de la page pleine servait aussi la sidebar. Le défaut de
# Michael ne s'y voyait donc pas : il ping DEPUIS SON TRAVAIL, sur une page qui
# ne connaît pas cette conversation. C'est de LÀ qu'il faut regarder, et le
# premier test part de `root_path` pour cette raison précise.
#
# Cable `async` en test : les deux navigateurs parlent au même process, donc
# une vraie diffusion traverse.
class PingRealtimeSystemTest < ApplicationSystemTestCase
  setup do
    @un = users(:one)
    @deux = users(:two)
    @hub = @un.memberships.order(:created_at, :id).first.hub
    # La session s'ouvre sur le PREMIER hub du user : sans ce ménage, la
    # session 2 démarre ailleurs et la conversation est hors champ.
    [ @un, @deux ].each do |u|
      Membership.find_or_create_by!(user: u, hub: @hub) { |m| m.role = "member" }
      Membership.where(user: u).where.not(hub_id: @hub.id).delete_all
    end
    @conversation = PingConversation.one_on_one(hub: @hub, users: [ @un, @deux ])
    @conversation.ping_messages.destroy_all
  end

  test "la Messagerie reçoit en direct ce que l'autre écrit, l'édite et le retire" do
    sign_in_as @un
    visit messagerie_ping_path(@conversation)
    assert_selector "[data-testid=messagerie-panneau] [data-testid=ping-room]", wait: ATTENTE_SERVEUR
    assert_selector "#ping_empty"

    message = ecrire_depuis_la_session_deux("Le fil bouge tout seul")

    assert_selector "##{message.dom_id}", text: "Le fil bouge tout seul", wait: ATTENTE_SERVEUR
    # L'état vide a disparu : sans son retrait, « Démarre la conversation »
    # resterait affiché au-dessus du message qui vient de le démentir.
    assert_no_selector "#ping_empty"
    assert_equal 1, page.evaluate_script("document.querySelectorAll('[id=\"#{message.dom_id}\"]').length")

    # Le message porte un corps riche (envoyé par le composer) : c'est lui qu'on édite.
    message.update!(rich_body: "Corrigé depuis l'autre bout")
    assert_selector "##{message.dom_id}", text: "Corrigé depuis l'autre bout", wait: ATTENTE_SERVEUR

    dom = message.dom_id
    message.destroy!
    assert_no_selector "##{dom}", wait: ATTENTE_SERVEUR
  end

  private

  # La session 2 écrit par un VRAI geste navigateur, depuis sa Messagerie.
  def ecrire_depuis_la_session_deux(texte)
    using_session(:deux) do
      sign_in_as @deux
      visit messagerie_ping_path(@conversation)
      editeur_pret!("[data-testid=ping-composer-field]")
      saisir_dans_lediteur!("[data-testid=ping-composer-field]", texte)
      js_click "[data-testid=ping-send]"
      assert_selector "[data-testid=ping-message]", text: texte, wait: ATTENTE_SERVEUR
      assert_equal messagerie_ping_path(@conversation), current_path, "on reste dans la Messagerie"
    end
    @conversation.ping_messages.order(:created_at).last.tap do |m|
      assert m, "le message de la session 2 est en base"
    end
  end
end

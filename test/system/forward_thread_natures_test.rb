require "application_system_test_case"
require "action_mailbox/test_helper"

# #818 — les trois natures du fil d'un transfert, VUES : interne, sortante
# (partie chez l'expéditeur) et entrante (revenue de lui). L'ordre et les règles
# sont tenus par `test/integration/forward_threading_test.rb` ; ici on regarde,
# et c'est la capture jointe à la PR.
class ForwardThreadNaturesTest < ApplicationSystemTestCase
  include ActionMailbox::TestHelper

  setup do
    @user = users(:one)
    @user.update!(full_name: "Michael Brasseur")
    @hub = @user.memberships.order(:created_at, :id).first.hub
    @user.memberships.where.not(hub_id: @hub.id).delete_all

    # La page v1 d'un transfert redirige vers l'app React (`RedirectionReact`), sauf pour une session
    # Academy : c'est là que ce banc mesure la page v1 (le fil et ses natures).
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    inbox = @project.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    token = inbox.recordable.token

    receive_inbound_email_from_mail(
      to: "inbox-#{token}@in.terranova.semisto.org", from: "Claire Dupont <claire@pepiniere.exemple.be>",
      subject: "FWD: Devis haie fruitière", body: "Bonjour, voici le devis pour la haie.",
      message_id: "<origine@mail.exemple.be>"
    )
    @forward = Recording.where(recordable_type: "InboxForward").order(:created_at, :id).last

    @forward.comment!(creator: @user, body: "<div>On valide le budget avant de répondre.</div>")
    @forward.comment!(creator: @user, body: "<div>Merci Claire, c'est bon pour nous.</div>", kind: "reply")
    receive_inbound_email_from_mail(
      to: "inbox-#{token}@in.terranova.semisto.org", from: "Claire Dupont <claire@pepiniere.exemple.be>",
      subject: "Re: Devis haie fruitière", body: "Parfait, je lance la commande des plants.",
      in_reply_to: "<origine@mail.exemple.be>"
    )
  end

  test "le fil montre l'interne, le sortant et l'entrant sous le MÊME transfert" do
    sign_in_as @user
    visit inbox_forward_path(@forward)

    # #819 — `data-nature` sur la ligne partagée remplace les testids par nature.
    assert_selector "[data-testid=comment][data-nature=inbound]", count: 1, wait: ATTENTE_SERVEUR
    assert_selector "[data-testid=comment][data-nature=internal]", count: 1
    assert_selector "[data-testid=comment][data-nature=reply]", count: 1
    assert_selector "[data-testid=comment-reply-badge]"
    assert_selector "[data-testid=comment-inbound-badge]", text: /claire@pepiniere-exemple\.be/
    # #819 — et le fil est bien LE fil standard : bloc d'abonnés compris.
    assert_selector "[data-testid=comment-thread]"
    assert_selector "[data-testid=subscription-block]"
    screenshot_fullpage("818-fil-transfert-trois-natures")
  end
end

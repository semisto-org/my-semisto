require "test_helper"
require "action_mailbox/test_helper"

# #818 — « Comments and replies stay attached to the forwarded email ». Le sortant
# était déjà threadé ; l'entrant, lui, rouvrait un élément à chaque tour. Un
# aller-retour de trois messages donnait trois transferts distincts dans la boîte,
# et la discussion se perdait entre eux.
class ForwardThreadingTest < ActionDispatch::IntegrationTest
  include ActionMailbox::TestHelper
  include ActionMailer::TestHelper

  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    # La page v1 d'un transfert redirige vers l'app React (`RedirectionReact`), sauf pour une session
    # Academy : c'est là que ce banc mesure la page v1 (le lecteur React : `Transferts.test.tsx`).
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @inbox = @project.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    @token = @inbox.recordable.token
  end

  # ── L'aller-retour complet, tel que l'issue le décrit ────────────────────
  test "un transfert, une réponse sortante, la réponse du client : UN seul élément" do
    forward = recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie",
                       body: "Bonjour, voici le devis.")

    # Réponse interne SORTANTE : elle part, et pose son propre Message-ID.
    commentaire = forward.comment!(creator: @user, body: "<div>Voici le devis corrigé.</div>", kind: "reply")
    perform_enqueued_jobs { ForwardReplyMailer.with(comment: commentaire).reply.deliver_later }
    sortant = ActionMailer::Base.deliveries.last
    notre_id = sortant.message_id
    assert notre_id.present?, "le sortant doit porter NOTRE Message-ID, sinon la réponse ne se reconnaît pas"

    # Le client répond au message qu'il a sous les yeux : le nôtre.
    assert_no_difference -> { InboxForward.count } do
      recevoir_reponse(in_reply_to: "<#{notre_id}>", body: "Merci, c'est parfait pour nous.")
    end

    entrants = forward.children.where(recordable_type: "Comment").map(&:recordable).select(&:inbound?)
    assert_equal 1, entrants.size
    assert_includes entrants.first.body.to_s, "c'est parfait"
    assert_equal "client@exemple.be", entrants.first.from_email
  end

  # ── References seule (certains clients ne posent que celle-là) ───────────
  test "un entrant se rattache aussi par References" do
    forward = recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie", body: "Le devis.")

    assert_no_difference -> { InboxForward.count } do
      recevoir_reponse(references: "<origine@mail.exemple.be>", body: "Une précision.")
    end
    assert_equal 1, forward.children.where(recordable_type: "Comment").count
  end

  # ── AC 4 : un entrant non résolvable reste un nouveau transfert ──────────
  test "un entrant orphelin reste un nouvel élément" do
    recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie", body: "Le devis.")

    assert_difference -> { InboxForward.count }, 1 do
      recevoir_reponse(in_reply_to: "<jamais-vu@ailleurs.example>", body: "Sans rapport.")
    end
  end

  # ── Isolation : un identifiant d'un fil d'AILLEURS ne rattache rien ──────
  test "un Message-ID appartenant au fil d'un autre projet n'attire pas le courrier" do
    autre = Project.create!(hub: hubs(:catalunya), name: "Altre cercle", kind: "circle", creator: @user)
    autre_inbox = autre.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    autre_forward = Recording.compose!(
      bucket: autre, creator: @user, parent: autre_inbox,
      recordable: InboxForward.new(from_email: "algu@exemple.cat", subject: "FWD: Pressupost"),
      title: "FWD: Pressupost"
    )
    ForwardMessageId.remember(autre_forward, "ailleurs@mail.exemple.cat")

    # Le courrier arrive dans NOTRE boîte en citant le fil de l'autre projet.
    assert_difference -> { InboxForward.count }, 1 do
      recevoir_reponse(in_reply_to: "<ailleurs@mail.exemple.cat>", body: "Tentative.")
    end
    assert_equal 0, autre_forward.children.where(recordable_type: "Comment").count
  end

  # ── Les transferts d'avant la table restent joignables ──────────────────
  test "une réponse à un transfert antérieur à la table rejoint quand même son fil" do
    forward = recevoir(message_id: "ancien@mail.exemple.be", subject: "FWD: Ancien", body: "Vieux fil.")
    ForwardMessageId.delete_all # comme si le transfert datait d'avant #818

    assert_no_difference -> { InboxForward.count } do
      recevoir_reponse(in_reply_to: "<ancien@mail.exemple.be>", body: "Réponse tardive.")
    end
    assert_equal 1, forward.children.where(recordable_type: "Comment").count
  end

  # ── L'ingestion reste CALME (ISC-21) : aucune notification ───────────────
  test "un entrant threadé ne réveille personne" do
    forward = recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie", body: "Le devis.")
    forward.subscribe!(@user)

    assert_no_difference -> { Notification.count } do
      recevoir_reponse(in_reply_to: "<origine@mail.exemple.be>", body: "Merci.")
    end
  end

  # ── Les pièces jointes d'un entrant ne se perdent pas ────────────────────
  test "un entrant garde ses pièces jointes" do
    forward = recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie", body: "Le devis.")

    mail = Mail.new do
      to "inbox-TOKEN@in.terranova.semisto.org"
      from "client@exemple.be"
      subject "Re: Devis haie"
      in_reply_to "<origine@mail.exemple.be>"
      text_part { body "Voici le plan signé." }
      add_file filename: "plan.txt", content: "un plan"
    end
    mail.to = "inbox-#{@token}@in.terranova.semisto.org"
    receive_inbound_email_from_source(mail.to_s)

    commentaire = forward.children.where(recordable_type: "Comment").last.recordable
    assert commentaire.inbound?
    assert_equal [ "plan.txt" ], commentaire.attachments.map { |a| a.filename.to_s }
  end

  # ── La spine refuse un entrant hors d'un transfert ───────────────────────
  test "un commentaire entrant sous autre chose qu'un transfert est rejeté au modèle" do
    board = @project.install_tool!(kind: "message_board", name: "Board", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Un message")
    assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @project, creator: @user, parent: message,
                         recordable: Comment.new(kind: "inbound"))
    end
  end

  # ── Le web ne fabrique pas un « reçu du client » ─────────────────────────
  test "le composer web ne peut pas forger un entrant" do
    forward = recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie", body: "Le devis.")
    sign_in_as @user
    post switch_hub_path(@hub)

    post inbox_forward_comments_path(forward),
         params: { comment: { body: "<div>Faux client.</div>", kind: "inbound" } }
    assert_equal "internal", forward.children.where(recordable_type: "Comment").last.recordable.kind
  end

  # ── AC 3 : la page distingue les trois natures ───────────────────────────
  test "la page du transfert distingue interne, sortant et entrant" do
    forward = recevoir(message_id: "origine@mail.exemple.be", subject: "FWD: Devis haie", body: "Le devis.")
    forward.comment!(creator: @user, body: "<div>Note interne.</div>")
    forward.comment!(creator: @user, body: "<div>Réponse partie.</div>", kind: "reply")
    recevoir_reponse(in_reply_to: "<origine@mail.exemple.be>", body: "Réponse revenue.")

    sign_in_as @user
    post switch_hub_path(@hub)
    get inbox_forward_path(forward)
    assert_response :success

    assert_select "[data-testid=comment-reply-badge]", 1
    assert_select "[data-testid=comment-inbound-badge]", text: /client@exemple\.be/
    # #819 — la distinction vit maintenant dans la ligne PARTAGÉE du fil, qui
    # porte un `data-nature` plutôt qu'un testid par nature : la nature est un
    # attribut du commentaire, pas une sorte d'élément. Ce que ça prouve est
    # inchangé — trois natures, une par commentaire, sous le MÊME transfert.
    assert_select "[data-testid=comment][data-nature=inbound]", 1
    assert_select "[data-testid=comment][data-nature=internal]", 1
    assert_select "[data-testid=comment][data-nature=reply]", 1
  end

  private

  def recevoir(message_id:, subject:, body:)
    receive_inbound_email_from_mail(
      to: "inbox-#{@token}@in.terranova.semisto.org",
      from: "client@exemple.be",
      subject: subject,
      body: body,
      message_id: "<#{message_id}>"
    )
    Recording.where(recordable_type: "InboxForward").order(:created_at, :id).last
  end

  def recevoir_reponse(body:, in_reply_to: nil, references: nil)
    entetes = { to: "inbox-#{@token}@in.terranova.semisto.org", from: "client@exemple.be",
                subject: "Re: Devis haie", body: body }
    entetes[:in_reply_to] = in_reply_to if in_reply_to
    entetes[:references] = references if references
    receive_inbound_email_from_mail(**entetes)
  end
end

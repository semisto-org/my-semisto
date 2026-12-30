require "test_helper"

# 1100 §4.4/§4.7 — la réponse sortante d'un forward : « add internal comments
# for your team, or reply directly to the original sender ». Un commentaire
# kind "reply" part par email à l'expéditeur d'origine, threadé sur le
# message_id entrant, et reste dans le fil comme n'importe quel commentaire.
class ForwardRepliesTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # La page v1 d'un transfert redirige vers l'app React (`RedirectionReact`), sauf pour une session
    # Academy : c'est là que ce banc mesure la page v1 (le lecteur React : `Transferts.test.tsx`).
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user)
    @project.project_memberships.create!(user: @user)
    root = @project.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    @forward = Recording.compose!(
      bucket: @project, creator: @user, parent: root,
      recordable: InboxForward.new(from_name: "Client X", from_email: "client@exemple.be",
                                   subject: "FWD: Devis haie fruitière", message_id: "abc123@mail.exemple.be"),
      title: "FWD: Devis haie fruitière"
    )
  end

  # ── La réponse part à l'expéditeur d'origine, threadée ──────────────────
  test "a reply comment goes out by email to the original sender" do
    assert_enqueued_emails 1 do
      post inbox_forward_comments_path(@forward),
           params: { comment: { body: "<div>Voici le devis corrigé.</div>", kind: "reply" } }
    end
    comment = @forward.children.where(recordable_type: "Comment").last
    assert comment.recordable.reply?

    perform_enqueued_jobs
    email = ActionMailer::Base.deliveries.last
    assert_equal [ "client@exemple.be" ], email.to
    assert_match(/\ARe: Devis haie fruitière/, email.subject)
    assert_includes email.in_reply_to.to_s, "abc123@mail.exemple.be"
    # La boucle se referme : une réponse du client revient dans le projet.
    inbox = @forward.parent.recordable
    assert_equal [ inbox.inbound_address ], email.reply_to
    assert_match "Voici le devis corrigé", email.html_part ? email.html_part.body.to_s : email.body.to_s
  end

  # ── Un commentaire ordinaire ne part jamais par email ───────────────────
  test "an internal comment sends no email" do
    assert_no_enqueued_emails do
      post inbox_forward_comments_path(@forward),
           params: { comment: { body: "<div>Note interne.</div>" } }
    end
    assert_equal "internal", @forward.children.where(recordable_type: "Comment").last.recordable.kind
  end

  # ── La spine refuse un reply hors d'un forward (chemin API compris) ─────
  test "a reply comment under a plain message is rejected at the model" do
    board = @project.install_tool!(kind: "message_board", name: "Board", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Un message")
    assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @project, creator: @user, parent: message,
                         recordable: Comment.new(kind: "reply"))
    end
  end

  test "a reply under a forward without a sender email is rejected" do
    without_email = Recording.compose!(
      bucket: @project, creator: @user, parent: @forward.parent,
      recordable: InboxForward.new(from_name: "Anonyme", subject: "FWD: sans adresse"),
      title: "FWD: sans adresse"
    )
    assert_raises(ActiveRecord::RecordInvalid) do
      Recording.compose!(bucket: @project, creator: @user, parent: without_email,
                         recordable: Comment.new(kind: "reply"))
    end
  end

  # ── Un kind forgé est refusé au modèle ──────────────────────────────────
  test "a forged kind is invalid" do
    assert_not Comment.new(kind: "autre").valid?
  end

  # ── Le contrôleur ne laisse passer que les kinds connus ─────────────────
  test "the web path whitelists kind and falls back to internal" do
    assert_no_enqueued_emails do
      post inbox_forward_comments_path(@forward),
           params: { comment: { body: "<div>Essai.</div>", kind: "autre" } }
    end
    assert_equal "internal", @forward.children.where(recordable_type: "Comment").last.recordable.kind
  end

  # ── Le fil dit qu'une réponse est partie, et à qui ──────────────────────
  test "the thread shows the outbound badge on reply comments" do
    @forward.comment!(creator: @user, body: "<div>Réponse partie.</div>", kind: "reply")
    get inbox_forward_path(@forward)
    assert_select "[data-testid=comment-reply-badge]", text: /client@exemple\.be/
  end

  # ── Le composer n'offre la réponse que si l'expéditeur est connu ────────
  test "the composer offers the reply choice only when the sender is known" do
    get inbox_forward_path(@forward)
    assert_select "[data-testid=comment-kind-reply]"

    without_email = Recording.compose!(
      bucket: @project, creator: @user, parent: @forward.parent,
      recordable: InboxForward.new(from_name: "Anonyme", subject: "FWD: sans adresse"),
      title: "FWD: sans adresse"
    )
    get inbox_forward_path(without_email)
    assert_select "[data-testid=comment-kind-reply]", 0
  end
end

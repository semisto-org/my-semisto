require "test_helper"

# #819 — la page d'un transfert d'e-mail rend LE fil standard, et plus une copie
# faite à la main.
#
# Ce que la copie coûtait, et que personne ne voyait : pas de bloc d'abonnés —
# donc aucun moyen de suivre un transfert ni d'y ajouter quelqu'un, alors que
# `SubscriptionsController#create` sait abonner un tiers depuis #740 —, pas de
# références croisées, et pas de ··· par commentaire, donc pas d'édition. Un
# transfert restait sans destinataire à vie, sauf @mention.
#
# Les TROIS natures du fil (interne / sortante / entrante) sont tenues par
# `forward_threading_test` et `forward_replies_test` ; ici on prouve ce que le
# fil standard RAMÈNE.
class ForwardStandardThreadTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @other_one = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    # La page v1 d'un transfert redirige vers l'app React (`ReactRedirect`), sauf pour une session
    # Academy : c'est là que ce banc mesure la page v1 (le lecteur React : `Transferts.test.tsx`).
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "academy", creator: @user)
    @project.project_memberships.find_or_create_by!(user: @user)
    @project.project_memberships.find_or_create_by!(user: @other_one)
    @inbox = @project.install_tool!(kind: "inbox", name: "Transferts", creator: @user).root_recording
    @forward = Recording.compose!(
      bucket: @project, creator: @user, parent: @inbox,
      recordable: InboxForward.new(from_name: "Client X", from_email: "client@exemple.be",
                                   subject: "FWD: Devis haie fruitière", message_id: "abc123@mail.exemple.be"),
      title: "FWD: Devis haie fruitière"
    )
  end

  # ── AC 1 : c'est bien LE fil partagé, radios comprises ──────────────────
  test "la page du transfert rend le fil standard sans perdre les radios" do
    get inbox_forward_path(@forward)
    assert_response :success

    assert_select "[data-testid=comment-thread]", 1, "la page doit rendre `shared/comment_thread`, pas une copie"
    assert_select "[data-testid=comment-form]", 1
    # Le choix interne / réponse à l'expéditeur survit au passage au fil partagé.
    assert_select "[data-testid=comment-kind-reply]", 1
    assert_select "input[type=radio][name=?][value=?]", "comment[kind]", "internal"
    assert_select "input[type=radio][name=?][value=?]", "comment[kind]", "reply"
  end

  # ── AC 2 : le bloc d'abonnés apparaît, avec ses trois gestes ────────────
  test "le bloc d'abonnés apparaît sur la page du transfert" do
    @forward.subscribe!(@user)
    get inbox_forward_path(@forward)
    assert_response :success

    assert_select "[data-testid=subscription-block]", 1
    assert_select "[data-testid=subscription-sentence]"           # « X sera prévenu… »
    assert_select "[data-testid=subscription-people-trigger]"     # Ajouter/retirer des personnes…
    assert_select "[data-testid=subscription-self-toggle]"        # Ne pas me notifier
  end

  # ── AC 2 (suite) : abonner un tiers PRODUIT une notification ────────────
  #
  # Le bouton ne vaut que par ce qu'il déclenche : on suit le chemin web entier
  # — le geste du panneau, puis un commentaire — et on regarde la boîte de
  # l'abonné. C'est le pipeline `notify!` existant, pas un nouveau.
  test "un abonné ajouté depuis le bloc est notifié du commentaire suivant" do
    post subscriptions_path(recording_id: @forward.id, user_id: @other_one.id)
    assert @forward.reload.subscribed?(@other_one), "le geste du bloc doit VRAIMENT abonner"

    assert_difference -> { Notification.where(recipient: @other_one).count }, 1 do
      post inbox_forward_comments_path(@forward), params: { comment: { body: "<div>Note interne.</div>" } }
    end
  end

  # ── AC 3 : un commentaire du transfert s'édite comme partout ailleurs ────
  test "un commentaire du transfert s'édite depuis son ···" do
    comment = @forward.comment!(creator: @user, body: "<div>Premier jet avec une faute.</div>")

    get inbox_forward_path(@forward)
    assert_select "form[data-testid=comment-edit-form]", 1,
      "le ··· du commentaire — donc l'édition — manquait tant que le fil était refait à la main"

    patch comment_path(comment), params: { comment: { body: "<div>Corrigé.</div>" } }
    assert_response :redirect
    assert_includes comment.reload.recordable.body.to_s, "Corrigé"
  end

  # ── AC 4 : les références croisées apparaissent ─────────────────────────
  test "les références croisées apparaissent sur la page du transfert" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    source = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                recordable: Message.new, title: "On en reparle lundi")
    source.recordable.update!(body: "<div>cf <a href=\"#{inbox_forward_path(@forward)}\">le transfert</a></div>")

    get inbox_forward_path(@forward)
    assert_select "[data-testid=recording-references] [data-testid=recording-reference]", 1
    assert_includes response.body, "On en reparle lundi"
  end

  # ── Le fil partagé n'impose ses radios QU'ICI ───────────────────────────
  #
  # `composer_fields` est un crochet : s'il fuyait sur les douze autres écrans à
  # fil, on aurait remplacé une architecture parallèle par une contamination.
  test "le composeur d'un message ordinaire n'a pas de radios de nature" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                 recordable: Message.new, title: "Un message")
    message.recordable.update!(body: "<div>corps</div>")

    get message_path(message)
    assert_response :success
    assert_select "[data-testid=comment-thread]", 1
    assert_select "[data-testid=comment-kind-reply]", 0
    assert_select "input[type=radio][name=?]", "comment[kind]", 0
  end
end

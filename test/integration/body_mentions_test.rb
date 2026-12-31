require "test_helper"

# #786 — citer quelqu'un dans le CORPS d'un message, d'une carte ou d'un
# document le prévient, abonné ou non (parité Basecamp art. 1086). Le scan vit
# au modèle (`BodyMentions`), extrait de la note de to-do qui était jusqu'ici la
# seule à le faire : le test passe donc par la porte web ET par la spine API,
# parce que c'est justement ce que « au modèle » achète.
class BodyMentionsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @quoted = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @author
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @author)
    [ @author, @quoted ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @author).root_recording
  end

  test "un @handle dans le corps d'un message crée la Mention, abonne et notifie" do
    assert_difference -> { Mention.count }, 1 do
      post message_board_messages_path(@board),
           params: { message: { title: "Chantier", body: "<div>@#{@quoted.handle} tu peux venir ?</div>" },
                     notify: "none" }
    end
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    mention = Mention.last
    assert_equal message, mention.mentionable
    assert_equal @quoted, mention.mentioned_user
    assert message.subscribed?(@quoted), "le cité doit suivre le fil"
    assert Notification.exists?(recipient: @quoted, recording: message, kind: "mention")
  end

  test "une @mention dans une carte crée la Mention et notifie" do
    table = @project.install_tool!(kind: "card_table", name: "Cartes", creator: @author).root_recording
    column = table.children.where(recordable_type: "CardColumn").first ||
              Recording.compose!(bucket: @project, creator: @author, parent: table,
                                 recordable: CardColumn.new, title: "En cours")

    assert_difference -> { Mention.count }, 1 do
      Recording.compose!(bucket: @project, creator: @author, parent: column,
                         recordable: Card.new(content: "<div>pour @#{@quoted.handle}</div>"), title: "Semis")
    end
    card = Recording.where(recordable_type: "Card").order(:created_at).last
    assert_equal @quoted, Mention.last.mentioned_user
    assert Notification.exists?(recipient: @quoted, recording: card, kind: "mention")
  end

  test "une @mention dans un document crée la Mention et notifie" do
    vault = @project.install_tool!(kind: "vault", name: "Coffre", creator: @author).root_recording

    assert_difference -> { Mention.count }, 1 do
      post vault_documents_path(vault),
           params: { document: { title: "Protocole", body: "<div>relu par @#{@quoted.handle}</div>" },
                     notify: "none" }
    end
    doc = Recording.where(recordable_type: "Document").order(:created_at).last
    assert Notification.exists?(recipient: @quoted, recording: doc, kind: "mention")
  end

  test "éditer le corps ajoute puis retire, sans re-notifier l'inchangé" do
    post message_board_messages_path(@board),
         params: { message: { title: "Chantier", body: "<div>@#{@quoted.handle} présent ?</div>" }, notify: "none" }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    # Re-sauvegarder en gardant la citation : rien de neuf.
    assert_no_difference -> { Notification.where(kind: "mention").count } do
      assert_no_difference -> { Mention.count } do
        patch message_path(message), params: { message: { body: "<div>@#{@quoted.handle} présent samedi ?</div>" } }
      end
    end

    # La retirer la purge.
    assert_difference -> { Mention.count }, -1 do
      patch message_path(message), params: { message: { body: "<div>On se retrouve samedi</div>" } }
    end
    assert_not Mention.exists?(mentionable: message, mentioned_user: @quoted)
  end

  # Le critère anti-double-coup : « a publié » est moins parlant que « t'a
  # mentionné », et recevoir les deux pour un seul geste est du bruit.
  test "être cité ET dans les abonnés ne produit qu'une notification" do
    @project.project_memberships.find_by(user: @quoted).update!(notify: true)

    post message_board_messages_path(@board),
         params: { message: { title: "Chantier", body: "<div>@#{@quoted.handle} ?</div>" }, notify: "subscribers" }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    notifs = Notification.where(recipient: @quoted, recording: message)
    assert_equal 1, notifs.count, "un seul geste, une seule notification"
    assert_equal "mention", notifs.first.kind
  end

  # Ce que « au modèle » achète : la spine API écrit les mêmes recordables sans
  # traverser une seule de nos vues.
  test "la spine API notifie aussi les cités" do
    token = ApiToken.create!(user: @author, hub: @hub, name: "test")
    auth = { "Authorization" => "Bearer #{token.raw_token}" }

    assert_difference -> { Mention.count }, 1 do
      post "/api/v1/recordings",
           params: { type: "Message", project_id: @project.id, parent_id: @board.id,
                     title: "Via API", body: "<div>@#{@quoted.handle} regarde</div>" },
           headers: auth
    end
    assert_response :created
    rec = Recording.find(JSON.parse(response.body).dig("recording", "id"))
    assert Notification.exists?(recipient: @quoted, recording: rec, kind: "mention")
  end

  test "sans Current.user (import, job), la sauvegarde reste silencieuse" do
    message = Recording.compose!(bucket: @project, creator: @author, parent: @board,
                                 recordable: Message.new, title: "Repris")
    Current.reset
    assert_no_difference -> { Mention.count } do
      message.recordable.update!(body: "<div>legacy — @#{@quoted.handle}</div>")
    end
  end
end

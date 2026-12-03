require "test_helper"

# Pings — Basecamp 5 parity (article 1074). ISC-60, 62, 67, 68, 69, 71, 72, 75.
class PingsParityWebTest < ActionDispatch::IntegrationTest
  setup do
    @one = users(:one)
    @two = users(:two)
    @hub = hubs(:wallonie)
    Membership.find_or_create_by!(user: @one, hub: @hub).update!(role: "admin")
    @three = User.create!(email_address: "three@terranova.test", password: "password-three-123", full_name: "Trois")
    Membership.create!(user: @three, hub: @hub, role: "member")
    sign_in_as @one
    post switch_hub_path(@hub)
  end

  # ISC-60 / ISC-71 — group ping with a name
  test "create a group ping with multiple people and a name" do
    assert_difference -> { PingConversation.count }, 1 do
      post pings_path, params: { name: "Équipe verger", user_ids: [ @two.id, @three.id ] }
    end
    c = PingConversation.order(:created_at).last
    assert_equal [ @one.id, @two.id, @three.id ].sort, c.participants.map(&:id).sort
    assert_equal "Équipe verger", c.name
    assert c.group?
  end

  # ISC-72 — rename / add / leave
  test "rename a group ping" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, @three ])
    patch ping_path(c), params: { ping_conversation: { name: "Nouveau nom" } }
    assert_equal "Nouveau nom", c.reload.name
  end

  test "add a member to a group ping" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    assert_difference -> { c.ping_participants.count }, 1 do
      post add_member_ping_path(c), params: { user_id: @three.id }
    end
  end

  test "leave a group ping" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, @three ])
    assert_difference -> { c.ping_participants.count }, -1 do
      delete leave_ping_path(c)
    end
    assert_not c.reload.participants.include?(@one)
  end

  # ISC-67 — reply with quote
  test "reply to a message stores and shows the quoted original" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    original = c.ping_messages.create!(creator: @two, body: "Question difficile ?")
    post ping_ping_messages_path(c), params: { ping_message: { body: "Voici la réponse", reply_to_id: original.id } }
    reply = c.ping_messages.order(:created_at).last
    assert_equal original.id, reply.reply_to_id
    get ping_path(c)
    assert_match "Question difficile ?", response.body
  end

  # ISC-68 — edit / delete own; cannot touch others'
  test "edit own message" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    m = c.ping_messages.create!(creator: @one, body: "Brouillon")
    patch ping_ping_message_path(c, m), params: { ping_message: { body: "Corrigé" } }
    assert_equal "Corrigé", m.reload.body
  end

  test "cannot edit someone else's message" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    m = c.ping_messages.create!(creator: @two, body: "Pas à moi")
    patch ping_ping_message_path(c, m), params: { ping_message: { body: "Piraté" } }
    assert_response :forbidden
    assert_equal "Pas à moi", m.reload.body
  end

  test "delete own message removes it for everyone" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    m = c.ping_messages.create!(creator: @one, body: "À supprimer")
    assert_difference -> { PingMessage.count }, -1 do
      delete ping_ping_message_path(c, m)
    end
  end

  # ISC-69 — boost a ping message
  test "boost a ping message" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    m = c.ping_messages.create!(creator: @two, body: "Bravo")
    assert_difference -> { Boost.count }, 1 do
      post boost_ping_ping_message_path(c, m), params: { content: "🚀" }
    end
    assert_equal "🚀", m.boosts.reload.last.content
  end

  # ISC-62 — a member cannot ping someone they share no project with
  test "a member cannot ping someone they share no project with" do
    Membership.find_or_create_by!(user: @one, hub: @hub).update_column(:role, "member")
    assert_no_difference -> { PingConversation.count } do
      post pings_path(user_id: @three.id)
    end
    # Le refus renvoie à la Messagerie, là où l'on ping désormais (2026-10-05).
    assert_redirected_to messagerie_path
  end

  # ISC-75 — cross-hub isolation
  test "cannot start a ping with a user from another hub" do
    outsider = User.create!(email_address: "cat@terranova.test", password: "password-cat-1234", full_name: "Cat")
    Membership.create!(user: outsider, hub: hubs(:catalunya), role: "member")
    assert_no_difference -> { PingConversation.count } do
      post pings_path(user_id: outsider.id)
    end
    assert_equal 0, PingConversation.joins(:ping_participants).where(ping_participants: { user_id: outsider.id }).count
  end

  # ISC-73 — archive (irreversible, removes for everyone)
  test "archiving a ping removes it from the list" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "Coucou archive")
    post archive_ping_path(c)
    assert c.reload.archived?

    # La liste des conversations vit dans la Messagerie (2026-10-05).
    get messagerie_path
    assert_no_match messagerie_ping_path(c), response.body
  end

  # ISC-74 — read / unread
  test "a new message marks the conversation unread until visited" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "Tu as vu ?")
    assert c.unread_for?(@one)

    get ping_path(c) # visiting marks read
    assert_not c.reload.unread_for?(@one)
  end

  # ISC-74 — la recherche dans les conversations. Elle a suivi les pings dans la
  # Messagerie (2026-10-05) : un filtre client sur la colonne, qui couvre les
  # canaux ET les messages directs. Le filtrage lui-même est du JS.
  test "la recherche des conversations vit dans la Messagerie" do
    c1 = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c1.ping_messages.create!(creator: @two, body: "parlons du verger")
    c2 = PingConversation.one_on_one(hub: @hub, users: [ @one, @three ])
    c2.ping_messages.create!(creator: @three, body: "réunion budget")

    get messagerie_path
    assert_select "[data-controller~=list-filter] [data-testid=messagerie-recherche]", 1
    assert_select "[data-testid=messagerie-direct][data-list-filter-target=row]", 2
    assert_select "[data-testid=messagerie-direct]", text: /#{Regexp.escape(c1.title_for(@one))}/
    assert_select "[data-testid=messagerie-direct]", text: /#{Regexp.escape(c2.title_for(@one))}/
  end

  # ISC-65 — attachments in the composer
  test "post a message with a file attachment" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    file = fixture_file_upload("sample.txt", "text/plain")
    assert_difference -> { PingMessage.count }, 1 do
      post ping_ping_messages_path(c), params: { ping_message: { body: "Voici le doc", files: [ file ] } }
    end
    msg = c.ping_messages.order(:created_at).last
    assert msg.files.attached?
    assert_equal "sample.txt", msg.files.first.filename.to_s
  end

  # ISC-70 — see all files
  test "see all files lists the conversation attachments" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    m = c.ping_messages.create!(creator: @one, body: "doc")
    m.files.attach(io: StringIO.new("hello"), filename: "rapport.txt", content_type: "text/plain")
    get files_ping_path(c)
    assert_response :success
    assert_match "rapport.txt", response.body
  end

  # ISC-71 — group cover image
  test "set a group cover image" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, @three ])
    patch ping_path(c), params: { ping_conversation: { cover: fixture_file_upload("sample.txt", "image/png") } }
    assert c.reload.cover.attached?
  end

  # ISC-63 — start a ping from a project's people.
  #
  # #743 — le geste a DÉMÉNAGÉ : le bloc « Membres » du corps de la page projet
  # est parti (il doublait les avatars de la barre permanente), et sourdine +
  # « Pinguer » vivent maintenant sur les lignes de « Qui participe ». Le test
  # suit le geste plutôt que de disparaître avec l'écran d'origine — et vérifie
  # au passage que la page projet ne le porte PLUS, pour que le doublon ne
  # revienne pas en douce.
  test "project members can be pinged from the project's people page" do
    project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @one)
    project.project_memberships.create!(user: @one)
    project.project_memberships.create!(user: @two)

    get project_people_path(project)
    assert_response :success
    assert_select "[data-testid=ping-from-project]"

    get project_path(project)
    assert_response :success
    assert_select "[data-testid=ping-from-project]", 0
  end

  # ISC-61 — pings appear in the Hey! sidebar
  test "the sidebar lists the user's pings" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "Coucou sidebar")
    get notifications_path
    assert_response :success
    assert_match ping_path(c), response.body
  end

  # ISC-83 — Nova est pingable par n'importe quel membre du hub, même non-admin.
  test "a non-admin member can see and ping Nova" do
    Membership.find_or_create_by!(user: User.nova, hub: @hub).update_column(:role, "member")
    sign_in_as @two # membre non-admin de Wallonie
    post switch_hub_path(@hub)

    # #771 — c'est le SÉLECTEUR de la barre qui liste les personnes pingables,
    # l'écran plein ayant disparu.
    get composer_pings_path
    assert_response :success
    assert_match "Nova", response.body

    assert_difference -> { PingConversation.count }, 1 do
      post pings_path, params: { user_id: User.nova.id }
    end
    assert_includes PingConversation.order(:created_at).last.participants, User.nova
  end

  # ISC-71 (art. 1074 §5.4) — l'icône corbeille retire la couverture.
  test "removing a group cover image" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, @three ])
    c.cover.attach(io: StringIO.new("cover"), filename: "cover.png", content_type: "image/png")
    assert c.cover.attached?

    patch ping_path(c), params: { ping_conversation: { remove_cover: "1" } }

    assert_not c.reload.cover.attached?
  end

  # Poser une couverture ne doit pas être un effet de bord du renommage.
  test "renaming a group ping keeps its cover" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, @three ])
    c.cover.attach(io: StringIO.new("cover"), filename: "cover.png", content_type: "image/png")

    patch ping_path(c), params: { ping_conversation: { name: "Verger nord" } }

    assert_equal "Verger nord", c.reload.name
    assert c.cover.attached?
  end

  # ISC-65 — une @mention est surlignée à l'écran, et ce qui est surligné est
  # exactement ce que le modèle a enregistré (le rendu lit les mentions, pas le texte).
  test "a mention is highlighted in the rendered conversation" do
    @two.update!(full_name: "Marie Dupont")
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @one, body: "@Marie tu relis le devis ?")

    get ping_path(c)

    assert_response :success
    assert_select ".text-brand-700", text: "@Marie" # 2026-10-06 — un lien vers la fiche quand la personne est connue
  end

  # Le corps est de la saisie utilisateur : il est échappé AVANT d'être enrichi.
  test "a mention body cannot inject markup" do
    @two.update!(full_name: "Marie Dupont")
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @one, body: "@Marie <script>alert(1)</script>")

    get ping_path(c)

    assert_response :success
    assert_no_match %r{<script>alert}, response.body
    assert_match "&lt;script&gt;", response.body
  end

  # ISC-61 (art. 1150 « click to open and reply ») — répondre à un ping depuis la
  # sidebar, sans quitter la page en cours.
  test "quick reply renders the conversation inside a turbo frame" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "tu peux passer ?")

    get quick_reply_ping_path(c)

    assert_response :success
    assert_select "turbo-frame#ping_quick_reply"
    assert_match "tu peux passer ?", response.body
  end

  test "opening a quick reply marks the conversation read" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "coucou")
    assert c.unread_for?(@one)

    get quick_reply_ping_path(c)

    assert_not c.reload.unread_for?(@one)
  end

  test "replying from the sidebar comes back to the frame, not the conversation page" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])

    assert_difference -> { c.ping_messages.count }, 1 do
      post ping_ping_messages_path(c, from: "sidebar"), params: { ping_message: { body: "oui, j'arrive" } }
    end

    assert_redirected_to quick_reply_ping_path(c)
  end

  test "replying from the conversation page still lands on the conversation" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])

    post ping_ping_messages_path(c), params: { ping_message: { body: "depuis la page" } }

    assert_redirected_to ping_path(c)
  end

  # ISC-75 — la réponse rapide n'est pas une porte dérobée vers un ping d'autrui.
  test "quick reply refuses a conversation the user is not part of" do
    other = User.create!(email_address: "outsider-quick@terranova.test", password: "password-outsider-3", full_name: "Dehors")
    Membership.create!(user: other, hub: @hub, role: "member")
    foreign = PingConversation.one_on_one(hub: @hub, users: [ @two, other ])

    # `show_exceptions :rescuable` en test : l'introuvable est RENDU en 404, pas levé.
    get quick_reply_ping_path(foreign)
    assert_response :not_found
  end

  # ISC-65 — le sélecteur d'emoji du composer (art. 1074 §5.3 : « composer behavior
  # mirrors Chat »). Il manquait des DEUX côtés ; le partial partagé le prouve ici
  # et sur le chat.
  test "the ping composer offers an emoji picker" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])

    get ping_path(c)

    assert_response :success
    assert_select "[data-testid=emoji-toggle]"
    assert_select "[data-testid=emoji-panel] button[data-emoji=?]", "🎉"
    assert_select "[data-emoji-picker-target=field]"
  end

  # ISC-70/73 (art. 1074 §5.3/5.5) — les actions secondaires vivent dans le menu
  # ••• en haut à droite, pas en boutons nus dans l'en-tête.
  test "secondary actions live behind the overflow menu" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two, @three ])

    get ping_path(c)

    assert_response :success
    assert_select "[data-testid=overflow-trigger]"
    assert_select "[data-testid=overflow-panel] [data-testid=ping-see-files]"
    assert_select "[data-testid=overflow-panel] [data-testid=ping-archive]"
    assert_select "[data-testid=overflow-panel] [data-testid=ping-leave]"
  end

  # Un ping 1:1 ne se quitte pas — on l'archive.
  test "a one-on-one ping offers no leave action" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])

    get ping_path(c)

    assert_select "[data-testid=ping-archive]"
    assert_select "[data-testid=ping-leave]", false
  end

  # ── Le registre du chat (2026-08-17) — art. 1074 : un Ping EST un Campfire
  # privé. Même anatomie que campfires/show, épinglée pièce par pièce.

  test "l'écran du ping est au registre du chat : hauteur tenue, bulles, composer riche" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "Salut !")

    get ping_path(c)
    assert_response :success

    # La page TIENT la hauteur (fill_height) et n'a plus de H1 : la barre dit où l'on est.
    assert_select "body.h-dvh", 1
    assert_select "main h1", 0
    assert_select "[data-testid=perma-toolbar]", 1
    # Le fil en column-reverse + la bulle + le ··· de la ligne.
    assert_select "#ping_messages.flex-col-reverse", 1
    assert_select "[data-testid=ping-message-bubble]", 1
    assert_select "[data-testid=ping-message-menu]", 1
    # Le composer est un éditeur RICHE avec la barre de mise en forme du chat.
    assert_select "lexxy-editor[toolbar=chat_format_bar]", 1
    assert_select "[data-testid=chat-format-bar]", 1
    assert_select "[data-testid=ping-format-toggle]", 1
    assert_select "input[type=text][name=?]", "ping_message[body]", 0, "le champ mono-ligne a disparu"
  end

  test "le fil porte des séparateurs de jour, comme le salon" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "Hier").update_column(:created_at, 1.day.ago)
    c.ping_messages.create!(creator: @one, body: "Aujourd'hui")

    get ping_path(c)
    assert_select "[data-testid=ping-day-divider]", 2
  end

  test "un message riche s'écrit, se miroite en plain et se rend en riche" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])

    post ping_ping_messages_path(c), params: { ping_message: { rich_body: "<p>Du <strong>gras</strong> dans un ping</p>" } }
    message = c.ping_messages.order(:id).last

    assert message.rich_body?, "le corps riche est enregistré"
    assert_equal "Du gras dans un ping", message.body, "le miroir plain nourrit Nova, la recherche et la sidebar"

    follow_redirect!
    assert_select "[data-testid=ping-message-body] strong", text: "gras"
  end

  test "un éditeur riche laissé vide n'écrit rien — la note vocale seule reste valide" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])

    audio = fixture_file_upload("voice-note.webm", "audio/webm")
    assert_difference -> { c.ping_messages.count }, 1 do
      assert_no_difference -> { ActionText::RichText.count } do
        post ping_ping_messages_path(c), params: { ping_message: { rich_body: "<p><br></p>", voice_note: audio } }
      end
    end
  end

  test "le ··· d'un message porte la grille de réaction et l'édition riche inline" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    mine = c.ping_messages.create!(creator: @one, body: "À corriger")
    theirs = c.ping_messages.create!(creator: @two, body: "Pas à moi")

    get ping_path(c)

    # La grille sur TOUTES les lignes ; l'édition et la suppression sur les miennes seulement.
    assert_select "##{mine.dom_id} [data-testid=ping-boost-menu-emoji]", Boost::QUICK_MENU.size
    assert_select "##{theirs.dom_id} [data-testid=ping-boost-menu-emoji]", Boost::QUICK_MENU.size
    assert_select "##{mine.dom_id} [data-testid=ping-message-edit-form]", 1
    assert_select "##{theirs.dom_id} [data-testid=ping-message-edit-form]", 0
    assert_select "##{mine.dom_id} [data-testid=ping-message-delete]", 1
    assert_select "##{theirs.dom_id} [data-testid=ping-message-delete]", 0
  end

  test "modifier un message par le ··· envoie du riche et le miroir suit" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    mine = c.ping_messages.create!(creator: @one, body: "avant")

    patch ping_ping_message_path(c, mine), params: { ping_message: { rich_body: "<p>après, en <em>italique</em></p>" } }

    assert_equal "après, en italique", mine.reload.body
    assert mine.rich_body?
  end
  # 2026-09-15 — un message de ping en TEXTE (ancien, ou posté par l'API) se
  # rend avec la grammaire du salon : « **gras** » se lit en gras, un retour à
  # la ligne reste un retour à la ligne. Le partial des pings avait sa propre
  # copie qui ne surlignait que les mentions — les anciennes réponses de Nova
  # y gardaient leurs astérisques.
  test "un message texte se rend avec la grammaire du chat (gras, retour à la ligne)" do
    c = PingConversation.one_on_one(hub: @hub, users: [ @one, @two ])
    c.ping_messages.create!(creator: @two, body: "Voici le **plan**\nligne deux <b>pas du HTML</b>")
    get ping_path(c)
    assert_response :success
    assert_select "[data-testid=ping-message-body]" do |corps|
      html = corps.first.to_html
      assert_includes html, "<strong>plan</strong>"
      assert_includes html, "<br>", "le retour à la ligne survit au rendu"
      assert_includes html, "&lt;b&gt;pas du HTML&lt;/b&gt;", "échappé d'abord, marqué ensuite"
    end
  end
end

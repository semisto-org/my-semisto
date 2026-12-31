require "test_helper"

class MessageBoardWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
    @board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
  end

  # #785 — publier un message ouvre le choix « qui est prévenu ». Avant, un
  # message publié n'arrivait dans la barre de notifications de personne.
  test "publier en choisissant des personnes les notifie et les abonne au fil" do
    other = users(:two)
    @project.project_memberships.create!(user: other)

    assert_difference -> { Notification.where(kind: "message").count }, 1 do
      post message_board_messages_path(@board),
           params: { message: { title: "Chantier samedi", body: "<div>On plante</div>" },
                     notify: "selected", notify_user_ids: [ other.id ] }
    end

    message = Recording.where(recordable_type: "Message").order(:created_at).last
    assert message.subscribed?(other), "la personne notifiée doit suivre le fil"
    assert_equal other, Notification.where(kind: "message").last.recipient
  end

  # Le bloc « qui est prévenu » du composeur (abonnés, personnes précises, personne) est celui de l'app
  # React (#293) : son contenu se prouve dans `api_my_project_message_write_test` (le composeur dit les
  # abonnés et les personnes à choisir) et `MessageEcrire.test.tsx` (les trois choix, à 44 px).

  test "le mode « personne » publie sans notifier" do
    other = users(:two)
    @project.project_memberships.create!(user: other)

    assert_no_difference -> { Notification.count } do
      assert_difference -> { Message.count }, 1 do
        post message_board_messages_path(@board),
             params: { message: { title: "Note interne", body: "<div>Rien d'urgent</div>" },
                       notify: "none" }
      end
    end
  end

  # Parité Basecamp : corriger un message ne redérange personne.
  test "l'édition d'un message ne re-notifie pas" do
    other = users(:two)
    @project.project_memberships.create!(user: other)
    post message_board_messages_path(@board),
         params: { message: { title: "Chantier", body: "<div>v1</div>" },
                   notify: "selected", notify_user_ids: [ other.id ] }
    message = Recording.where(recordable_type: "Message").order(:created_at).last

    assert_no_difference -> { Notification.count } do
      patch message_path(message), params: { message: { title: "Chantier (corrigé)", body: "<div>v2</div>" } }
    end
  end

  test "post a message, comment on it, and boost it (web round-trip)" do
    assert_difference -> { Message.count }, 1 do
      post message_board_messages_path(@board),
           params: { message: { title: "Bonjour", category: "Annonce", body: "<div>Salut l'équipe</div>" } }
    end
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    # La page du message (titre, fil, avatars) est celle de l'app React (#293) : `Message.test.tsx` et
    # `api_my_project_message_test` ; ici, la publication y mène, et le commentaire revient à son ancre.
    assert_redirected_to message_path(message)
    assert_equal "Bonjour", message.title

    assert_difference -> { Comment.count }, 1 do
      post message_comments_path(message), params: { comment: { body: "<div>Merci !</div>" } }
    end
    assert_redirected_to message_path(message)
    assert_match "Merci", message.comments.last.recordable.body.to_s

    assert_difference -> { Boost.count }, 1 do
      post boosts_path, params: { recording_id: message.id, content: "🙌" }
    end
  end

  # 1133 — les actions de gestion (archiver / déplacer / copier / corbeille) sont
  # regroupées derrière ••• ; l'engagement reste inline (parité Basecamp).
  test "le détail d'un message regroupe les actions de gestion derrière ••• " do
    # Session Academy : la page v1 d'un message d'un projet ordinaire est celle de l'app React (#293).
    session = session_academy!(hub: @hub, user: @user)
    table = session.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    post message_board_messages_path(table), params: { message: { title: "Bonjour", body: "<div>Salut</div>" } }
    message = Recording.where(recordable_type: "Message").order(:created_at).last
    get message_path(message)
    assert_response :success
    assert_select "[data-controller~=overflow-menu]" do
      assert_select "[data-testid=overflow-panel]" do
        assert_select "[data-testid=spine-archive]"
        assert_select "form[action=?]", trash_recording_path(message)
      end
    end
    # L'engagement reste inline (hors du •••).
    assert_select "[data-testid=boost-bar]"
    assert_select "[data-testid=copy-link]"
  end

  # Renommé le 2026-08-03 : ce ne sont plus des cartes mais des LIGNES de
  # liste, comme leur `li.article-list__item` (VISUAL-SPEC §10).
  test "the board lists messages as rows (avatar, excerpt, comment count)" do
    message = Recording.compose!(bucket: @project, creator: @user, parent: @board, recordable: Message.new, title: "Lancement du projet")
    message.recordable.update!(body: "On démarre la conception du jardin-forêt.")

    get message_board_path(@board, ancienne: 1)
    assert_response :success
    assert_match "Lancement du projet", response.body
    assert_match ApplicationController.helpers.avatar_bg(@user), response.body # shared avatar partial rendered
    assert_match "On démarre la conception", response.body                     # body excerpt surfaced
    # Plus de libellé « Aucun commentaire ». Mesuré sur leurs cinq messages :
    # trois portent une bulle avec leur nombre, DEUX n'en portent aucune —
    # la bulle est absente quand il n'y a rien à compter. Une ligne par message
    # pour annoncer qu'il ne s'est rien passé, c'est du bruit répété.
    assert_no_match(/Aucun commentaire/, response.body)

    message.comment!(creator: @user, body: "<div>Bien vu</div>")
    get message_board_path(@board, ancienne: 1)
    assert_match "1 commentaire", response.body
  end

  # 1075 — filtre par catégorie. Depuis le 2026-08-01 les catégories sont un
  # RÉFÉRENTIEL de projet (MessageCategory) et non plus les valeurs libres tapées
  # sur les messages : le filtre porte donc sur un id, pas sur un mot.
  test "filtre les messages par catégorie" do
    MessageCategory.seed_defaults!(@project)
    announcement = MessageCategory.find_by!(bucket: @project, name: I18n.t("message_categories.defaults.annonce"))
    question = MessageCategory.find_by!(bucket: @project, name: I18n.t("message_categories.defaults.question"))

    post message_board_messages_path(@board), params: { message: { title: "Récolte", message_category_id: announcement.id, body: "<div>x</div>" } }
    post message_board_messages_path(@board), params: { message: { title: "Compte rendu réunion", message_category_id: question.id, body: "<div>y</div>" } }

    # Sans filtre : les deux messages + la rangée de pills (Tous + les 5 du référentiel).
    get message_board_path(@board, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=mb-category-filter]", 1
    assert_select "[data-testid=mb-cat-all]", 1
    assert_select "[data-testid=mb-cat]", MessageCategory::DEFAULTS.size
    assert_match "Récolte", response.body
    assert_match "Compte rendu réunion", response.body

    # Filtré sur « Annonce » : seul le message Annonce.
    get message_board_path(@board, ancienne: 1, category: announcement.id)
    assert_response :success
    assert_match "Récolte", response.body
    assert_no_match(/Compte rendu réunion/, response.body)
  end

  # Le référentiel, c'est ce qui manquait : une chaîne libre ne se renomme pas.
  test "renommer une catégorie renomme aussi ce que portent les messages" do
    MessageCategory.seed_defaults!(@project)
    cat = MessageCategory.find_by!(bucket: @project, name: I18n.t("message_categories.defaults.annonce"))
    post message_board_messages_path(@board), params: { message: { title: "Récolte", message_category_id: cat.id, body: "<div>x</div>" } }
    message = Message.order(:created_at).last
    assert_equal I18n.t("message_categories.defaults.annonce"), message.category

    patch message_board_category_path(@board, cat), params: { message_category: { name: "Communiqué", emoji: "📣" } }
    assert_redirected_to message_board_categories_path(@board)

    # Le miroir suit : sans ça, le message garderait l'ancien mot et le
    # référentiel mentirait.
    assert_equal "Communiqué", message.reload.category
    assert_equal "📣 Communiqué", message.category_label
  end

  test "supprimer une catégorie n'emporte pas les messages" do
    MessageCategory.seed_defaults!(@project)
    cat = MessageCategory.find_by!(bucket: @project, name: I18n.t("message_categories.defaults.annonce"))
    post message_board_messages_path(@board), params: { message: { title: "Récolte", message_category_id: cat.id, body: "<div>x</div>" } }
    message = Message.order(:created_at).last

    assert_no_difference -> { Message.count } do
      delete message_board_category_path(@board, cat)
    end

    message.reload
    assert_nil message.message_category_id
    assert_nil message.category, "le miroir doit être effacé, sinon la pastille affiche une catégorie disparue"
    assert_equal "Récolte", Recording.find_by(recordable: message).title
  end

  test "l'écran « Modifier les catégories » liste le référentiel et permet d'en ajouter" do
    get message_board_categories_path(@board, ancienne: 1)
    assert_response :success
    assert_select "[data-testid=category-row]", MessageCategory::DEFAULTS.size

    assert_difference -> { MessageCategory.where(bucket: @project).count }, 1 do
      post message_board_categories_path(@board), params: { message_category: { name: "Chantier", emoji: "🛠️" } }
    end
  end

  test "deux catégories du même nom ne coexistent pas dans un projet" do
    MessageCategory.seed_defaults!(@project)
    name = I18n.t("message_categories.defaults.annonce")

    assert_no_difference -> { MessageCategory.where(bucket: @project).count } do
      post message_board_categories_path(@board), params: { message_category: { name: name.downcase } }
    end
  end

  # ── Trier et filtrer la liste (relevés sur le Message Board de Basecamp) ────
  #
  # Leur barre porte « Sort by… » (Newest post / Latest comment / Alphabetically)
  # et « Filter… ». Le nôtre était figé sur « le plus récent », sans filtre.

  def position(title, corps: "<div>texte</div>", il_y_a: 0)
    rec = Recording.compose!(bucket: @project, creator: @user, parent: @board,
                             recordable: Message.new, title: title)
    rec.recordable.update!(body: corps)
    rec.update_column(:created_at, il_y_a.days.ago) if il_y_a.positive?
    rec
  end

  test "« Dernier commentaire » remonte le fil vivant, pas le plus récemment écrit" do
    former = position("Compte-rendu de mars", il_y_a: 30)
    recent = position("Note de service", il_y_a: 1)
    # Le VIEUX message vient d'être commenté : c'est lui qui est vivant.
    former.comment!(creator: @user, body: "<div>Toujours d'actualité ?</div>")

    get message_board_path(@board, ancienne: 1, sort: "latest_comment")

    titles = css_select("[data-testid=mb-message-title]").map(&:text)
    assert_equal [ "Compte-rendu de mars", "Note de service" ], titles,
      "« quel fil est vivant » n'est pas « qu'a-t-on écrit en dernier »"

    # Et le tri par défaut, lui, range bien par date d'écriture.
    get message_board_path(@board, ancienne: 1)
    assert_equal [ "Note de service", "Compte-rendu de mars" ], css_select("[data-testid=mb-message-title]").map(&:text)
    assert_equal recent.title, css_select("[data-testid=mb-message-title]").first.text
  end

  test "le tri alphabétique ignore la casse" do
    position("atelier taille")
    position("Zèbre")
    position("Émondage")

    get message_board_path(@board, ancienne: 1, sort: "alpha")

    titles = css_select("[data-testid=mb-message-title]").map(&:text)
    assert_equal [ "atelier taille", "Émondage", "Zèbre" ], titles,
      "sans LOWER, Postgres range « Zèbre » avant « atelier »"
  end

  test "« Filtrer… » cherche dans le titre ET dans le corps" do
    position("Point météo", corps: "<div>Trois semaines sans pluie</div>")
    position("Commande de paillage", corps: "<div>Vingt mètres cubes</div>")

    get message_board_path(@board, ancienne: 1, q: "meteo")
    assert_equal [ "Point météo" ], css_select("[data-testid=mb-message-title]").map(&:text),
      "personne ne tape les accents dans un champ de filtre"

    # Une phrase du CORPS : c'est ce dont on se souvient, pas du titre.
    get message_board_path(@board, ancienne: 1, q: "mètres cubes")
    assert_equal [ "Commande de paillage" ], css_select("[data-testid=mb-message-title]").map(&:text)
  end

  test "filtre, catégorie et tri se composent au lieu de s'effacer" do
    position("Zèbre")
    position("atelier")

    get message_board_path(@board, ancienne: 1, sort: "alpha", q: "atelier")

    assert_equal [ "atelier" ], css_select("[data-testid=mb-message-title]").map(&:text)
    # Le lien du champ « effacer » et ceux des catégories doivent conserver le tri,
    # sinon changer de filtre remet le tri à zéro sous les doigts.
    assert_select "[data-testid=mb-filter-clear][href*=?]", "sort=alpha"
    assert_select "[data-testid=mb-sort-alpha] span", text: "✓", count: 1
  end

  # T6 — leur barre de message porte « Edit » ; nous n'avions AUCUNE route
  # d'édition. Un message publié avec une faute restait faux pour toujours.
  test "un message publié peut être corrigé" do
    MessageCategory.seed_defaults!(@project)
    announcement = MessageCategory.find_by!(bucket: @project, name: I18n.t("message_categories.defaults.annonce"))
    post message_board_messages_path(@board), params: { message: { title: "Recolte", message_category_id: announcement.id, body: "<div>trois semaine</div>" } }
    recording = Recording.where(recordable_type: "Message").order(:created_at).last

    # La page du message est celle de l'app React (#293), et son « Modifier » (offert à l'auteur ou à un admin,
    # pas aux autres) se prouve dans `api_my_project_message_write_test` (`edit` de la page) et `Message.test.tsx`.
    get message_path(recording)
    assert_redirected_to "/app/projects/#{@project.id}/messages/#{recording.id}"

    get edit_message_path(recording)
    assert_redirected_to "/app/projects/#{@project.id}/messages/#{recording.id}/edit"

    question = MessageCategory.find_by!(bucket: @project, name: I18n.t("message_categories.defaults.question"))
    patch message_path(recording), params: { message: { title: "Récolte", message_category_id: question.id, body: "<div>trois semaines</div>" } }
    assert_redirected_to message_path(recording)

    recording.reload
    assert_equal "Récolte", recording.title
    assert_match "trois semaines", recording.recordable.body.to_s
    assert_equal question.id, recording.recordable.message_category_id
  end

  test "corriger un message laisse une trace au journal des modifications" do
    post message_board_messages_path(@board), params: { message: { title: "Recolte", body: "<div>x</div>" } }
    recording = Recording.where(recordable_type: "Message").order(:created_at).last

    assert_difference -> { recording.events.where(action: "updated").count }, 1 do
      patch message_path(recording), params: { message: { title: "Récolte", body: "<div>x</div>" } }
    end
  end

  test "on ne corrige pas un message d'un autre hub" do
    # `update` passe par `visible_recordings`, donc par le scope du hub courant.
    # Un admin de hub atteint les projets invite_only de SON hub (ISC-443) — ce
    # n'est donc pas là qu'est la frontière ; elle est entre les hubs.
    other_hub = hubs(:catalunya)
    other = Project.create!(hub: other_hub, name: "Cercle Cat", kind: "circle", creator: @user)
    board = other.install_tool!(kind: "message_board", name: "Avisos", creator: @user).root_recording
    message = Recording.compose!(bucket: other, creator: @user, parent: board, recordable: Message.new, title: "Privé")

    patch message_path(message), params: { message: { title: "Détourné" } }
    assert_response :not_found
    assert_equal "Privé", message.reload.title
  end
end

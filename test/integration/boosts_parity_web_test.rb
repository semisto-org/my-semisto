require "test_helper"

class BoostsParityWebTest < ActionDispatch::IntegrationTest
  setup do
    @user = users(:one)
    @hub = hubs(:wallonie)
    sign_in_as @user
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @user)
    @project.project_memberships.create!(user: @user)
  end

  test "boost a comment" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")
    comment = message.comment!(creator: @user, body: "<div>salut</div>")
    assert_difference -> { Boost.where(boostable: comment).count }, 1 do
      post boosts_path(recording_id: comment.id, content: "🙌")
    end
  end

  test "boost a document" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault, recordable: Document.new, title: "D")
    assert_difference -> { Boost.where(boostable: doc).count }, 1 do
      post boosts_path(recording_id: doc.id, content: "🙌")
    end
  end

  # 1099 — ✕ Remove exposé sur SES propres boosts (le backend destroy existait déjà).
  test "la page message expose un ✕ pour retirer son propre boost, pas celui d'un autre" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")
    mine = message.boost!(booster: @user, content: "🙌")
    message.boost!(booster: users(:two), content: "🔥")

    get message_path(message)
    assert_response :success
    assert_select "[data-testid=boost-chip]", 2
    # un seul ✕ (le mien) ; celui de l'autre n'est pas retirable
    assert_select "[data-testid=boost-remove]", 1

    # Le ✕ retire effectivement mon boost.
    assert_difference -> { Boost.where(boostable: message).count }, -1 do
      delete boost_path(mine)
    end

    # On ne peut pas retirer le boost d'un autre (403).
    other = message.boosts.find_by(booster: users(:two))
    delete boost_path(other)
    assert_response :forbidden
  end

  # ---- ISC-184 : le composeur, et le fait qu'il vienne du partial PARTAGÉ ----

  # Le même composeur doit apparaître sur DEUX surfaces distinctes : c'est ce qui
  # prouve qu'il vient de `shared/_boost_bar` et non d'un code par outil.
  def assert_boost_composer_rendered(path)
    get path
    assert_response :success
    assert_select "[data-testid=boost-bar] [data-testid=boost-composer]", 1, "#{path} doit rendre le composeur partagé"
    # La bande de quick-emoji : un formulaire par emoji, chacun postant SON contenu.
    assert_select "[data-testid=boost-quick]", Boost::QUICK.size
    Boost::QUICK.each do |emoji|
      assert_select "form[action=?]", boosts_path(content: emoji, recording_id: recording_id_in(path))
    end
    # Le champ court, plafonné (ISC-185 posé aussi côté formulaire).
    assert_select "[data-testid=boost-form] input[name=content][maxlength=?]", Boost::MAX_LENGTH.to_s
    # Le sélecteur d'emoji de l'app, câblé sur ce champ (ISC-65, partial existant).
    assert_select "[data-testid=boost-form] input[data-emoji-picker-target=field]"
    assert_select "[data-testid=boost-form] [data-testid=emoji-panel]"
  end

  test "the shared boost bar carries the composer on a message AND on a card (ISC-184)" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")
    table = @project.install_tool!(kind: "card_table", name: "Tableau", creator: @user).root_recording
    column = table.children.where(recordable_type: "CardColumn").order(:position).first
    card = Recording.compose!(bucket: @project, creator: @user, parent: column, recordable: Card.new, title: "C")

    @recording_ids = { message_path(message) => message.id, card_path(card) => card.id }
    assert_boost_composer_rendered message_path(message)
    assert_boost_composer_rendered card_path(card)
  end

  test "posting an arbitrary emoji from the composer field boosts with it (ISC-184)" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")

    # Un emoji HORS bande rapide — celui du picker système arrive par ce même champ.
    post boosts_path, params: { recording_id: message.id, content: "🦔" }
    assert_equal "🦔", message.boosts.order(:created_at).last.content
  end

  test "two different emoji on the same item render two chips (ISC-187 non régressé)" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")
    message.boost!(booster: @user, content: "🔥")
    message.boost!(booster: users(:two), content: "🌱")

    get message_path(message)
    assert_response :success
    assert_select "[data-testid=boost-chip]", 2
    assert_includes response.body, "🔥"
    assert_includes response.body, "🌱"
  end

  private

  def recording_id_in(path) = @recording_ids.fetch(path)

  # ── ISC-887 (#1034) — LE MÊME BOUTON SUR TOUTES LES SURFACES BOOSTABLES ────
  #
  # Michael : « Le bouton "Booster" doit être identique partout dans l'app. Il me
  # semble avoir vu plusieurs versions. » Il y en avait trois, et deux
  # comportements : les pages Document, Fichier et Lien externe postaient un 🙌
  # FIGÉ par un `button_to` bordé — pas de composeur, pas d'emojis rapides, pas
  # d'avatar du booster, pas de retrait.
  test "les surfaces boostables rendent LE MÊME bouton, dans la forme de la capture" do
    surfaces = surfaces_boostables

    formes = surfaces.map do |nom, chemin, _rec|
      get chemin
      assert_response :success
      bouton = css_select("[data-testid=boost-bar] [data-testid=boost-button]").first
      assert bouton, "#{nom} rend le bouton de la barre partagée"
      [ nom, bouton["class"].to_s.strip ]
    end

    uniques = formes.map(&:last).uniq
    assert_equal 1, uniques.size,
      "une seule forme pour toutes les surfaces, or : #{formes.inspect}"

    forme = uniques.first
    assert_includes forme, "bg-humus-50",  "pilule à fond crème"
    assert_includes forme, "text-humus-700", "texte brun foncé"
    assert_includes forme, "rounded-full", "pilule"
  end

  test "le bouton nomme la personne, et porte la fusée" do
    board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
    message = Recording.compose!(bucket: @project, creator: @user, parent: board, recordable: Message.new, title: "M")

    get message_path(message)
    bouton = css_select("[data-testid=boost-button]").first
    assert_equal I18n.t("ui.booster_x", name: @user.display_name.split(/[\s@]+/).first),
                 bouton.text.strip
    assert bouton.css("svg").any?, "l'icône fusée fait partie de la forme"
  end

  test "le mode compact reste une variante DÉCLARÉE du même partial" do
    checkin = @project.install_tool!(kind: "questionnaire", name: "Check-ins", creator: @user).root_recording
    question = Recording.compose!(bucket: @project, creator: @user, parent: checkin,
                                  recordable: Question.new(frequency: "weekly"),
                                  title: "Quoi de neuf ?")
    Recording.compose!(bucket: @project, creator: @user, parent: question,
                       recordable: Answer.new, title: "Rien")

    get question_path(question)
    assert_response :success
    bouton = css_select("[data-testid=boost-bar] [data-testid=boost-button]").first
    assert bouton, "la réponse de check-in porte le bouton, en compact"
    assert_includes bouton["class"].to_s, "bg-humus-50", "même pilule crème : c'est le même partial"
    assert_equal "", bouton.text.strip, "pastille seule — mais nommée pour qui n'a pas d'écran"
    assert_equal I18n.t("ui.booster_x", name: @user.display_name.split(/[\s@]+/).first),
                 bouton["aria-label"]
  end

  test "les testids existants sont CONSERVÉS sur toutes les surfaces unifiées" do
    surfaces_boostables.each do |nom, chemin, rec|
      rec.boost!(booster: @user, content: "🙌")
      get chemin
      assert_response :success
      assert_select "[data-testid=boost-bar]", 1, "#{nom} : boost-bar"
      assert_select "[data-testid=boost-chip]", 1, "#{nom} : boost-chip"
      assert_select "[data-testid=boost-remove]", 1, "#{nom} : boost-remove (mon propre boost)"
    end
  end

  test "le comportement ne change pas : le composeur ouvre, l'emoji poste, le ✕ retire" do
    vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
    doc = Recording.compose!(bucket: @project, creator: @user, parent: vault, recordable: Document.new, title: "D")

    # Le composeur — là où il n'y avait qu'un 🙌 figé.
    get document_path(doc)
    assert_select "[data-testid=boost-bar] [data-testid=boost-composer]", 1
    assert_select "[data-testid=boost-quick]", Boost::QUICK.size

    assert_difference -> { Boost.where(boostable: doc).count }, 1 do
      post boosts_path(recording_id: doc.id, content: "🌱")
    end
    assert_difference -> { Boost.where(boostable: doc).count }, -1 do
      delete boost_path(doc.boosts.last)
    end
  end

  private

  # Trois surfaces qui rendaient TROIS boutons différents avant #1034 : la page
  # d'un document, celle d'un fichier, celle d'une tâche.
  def surfaces_boostables
    @surfaces_boostables ||= begin
      vault = @project.install_tool!(kind: "vault", name: "Docs", creator: @user).root_recording
      doc = Recording.compose!(bucket: @project, creator: @user, parent: vault,
                               recordable: Document.new, title: "Guide")
      todoset = @project.install_tool!(kind: "todoset", name: "Tâches", creator: @user).root_recording
      liste = Recording.compose!(bucket: @project, creator: @user, parent: todoset,
                                 recordable: Todolist.new, title: "Chantier")
      tache = Recording.compose!(bucket: @project, creator: @user, parent: liste,
                                 recordable: Todo.new, title: "Commander les tuteurs")
      board = @project.install_tool!(kind: "message_board", name: "Annonces", creator: @user).root_recording
      message = Recording.compose!(bucket: @project, creator: @user, parent: board,
                                   recordable: Message.new, title: "Bienvenue")

      [ [ "document", document_path(doc), doc ],
        [ "tâche", todo_path(tache), tache ],
        [ "liste", todolist_path(liste), liste ],
        [ "message", message_path(message), message ] ]
    end
  end
end

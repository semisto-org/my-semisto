require "test_helper"

class RecordingSpineTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @author = users(:one)
    @other = users(:two)
    @project = Project.create!(hub: @hub, name: "Cercle IT", kind: "circle", creator: @author)
  end

  test "compose board -> message -> comment -> mention -> boost -> activity" do
    board = Recording.compose!(bucket: @project, creator: @author, recordable: MessageBoard.new, title: "Annonces")
    assert_equal "MessageBoard", board.recordable_type

    message = Recording.compose!(bucket: @project, creator: @author, parent: board,
                                 recordable: Message.new(category: "Annonce"), title: "Bonjour")
    message.recordable.update!(body: "<div>Salut l'équipe</div>")
    assert_equal @project, message.bucket
    assert_equal board, message.parent

    comment = message.comment!(creator: @other, body: "<div>Merci, @one</div>", mentioned: [ @author ])
    assert_equal 1, message.comments.count
    assert_equal "Comment", comment.recordable_type
    assert_equal 1, Mention.where(mentioned_user: @author).count
    assert message.subscribed?(@other), "commenter is subscribed to the message"
    assert message.subscribed?(@author), "mentioned user is subscribed to the message"

    message.boost!(booster: @author, content: "🙌")
    assert_equal 1, message.boosts.count

    assert Event.exists?(target: message, action: "commented")
  end

  test "recordings are isolated by hub via their bucket" do
    other_project = Project.create!(hub: hubs(:catalunya), name: "Cercle ES", kind: "circle", creator: @author)
    here = Recording.compose!(bucket: @project, creator: @author, recordable: MessageBoard.new, title: "A")
    there = Recording.compose!(bucket: other_project, creator: @author, recordable: MessageBoard.new, title: "B")

    assert_includes Recording.in_hub(@hub), here
    assert_not_includes Recording.in_hub(@hub), there
  end
  # --- #782 — un commentaire jeté quitte le fil de son porteur ---------------

  # `Recording#comments` ne filtrait pas le statut : le geste écrivait bien en
  # base, mais la ligne restait rendue. Tout ce qui dérive de `#comments` en
  # héritait — les deux fils partagés, `#thread`, les compteurs, la copie, et
  # jusqu'au lien PUBLIC. Le scope se prouve donc ici, à la source.
  test "un commentaire mis à la corbeille quitte le fil, le thread et les compteurs" do
    board = Recording.compose!(bucket: @project, creator: @author, recordable: MessageBoard.new, title: "Annonces")
    message = Recording.compose!(bucket: @project, creator: @author, parent: board,
                                 recordable: Message.new(category: "Annonce"), title: "Bonjour")
    guard = message.comment!(creator: @author, body: "<div>Je reste</div>")
    discarded = message.comment!(creator: @other, body: "<div>Je pars</div>")

    assert_equal 2, message.comments.count
    discarded.trash!

    assert_equal [ guard.id ], message.comments.pluck(:id), "le commentaire jeté quitte le fil"
    assert_equal 1, message.comments.size, "le ballon de comptage suit"
    commented = message.thread.select { |kind, _| kind == :comment }.map { |_, c| c.id }
    refute_includes commented, discarded.id, "le fil daté n'affiche plus un commentaire jeté"
  end

  test "restaurer un commentaire le remet à sa place chronologique dans le fil" do
    board = Recording.compose!(bucket: @project, creator: @author, recordable: MessageBoard.new, title: "Annonces")
    message = Recording.compose!(bucket: @project, creator: @author, parent: board,
                                 recordable: Message.new(category: "Annonce"), title: "Bonjour")
    first = message.comment!(creator: @author, body: "<div>Un</div>")
    middle = message.comment!(creator: @other, body: "<div>Deux</div>")
    last = message.comment!(creator: @author, body: "<div>Trois</div>")

    middle.trash!
    assert_equal [ first.id, last.id ], message.comments.pluck(:id)

    middle.restore!
    assert_equal [ first.id, middle.id, last.id ], message.comments.pluck(:id),
                 "le commentaire restauré revient entre les deux, pas à la fin"
  end

  # Une copie emportait les commentaires jetés : la discussion recopiée n'était
  # plus celle qu'on lisait à l'écran.
  test "la copie d'un recording n'emporte pas les commentaires jetés" do
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @author).root_recording
    list = Recording.compose!(bucket: @project, creator: @author, parent: todoset,
                               recordable: Todolist.new, title: "Semis")
    todo = Recording.compose!(bucket: @project, creator: @author, parent: list,
                              recordable: Todo.new, title: "Trier les graines")
    todo.comment!(creator: @author, body: "<div>Je suis copié</div>")
    todo.comment!(creator: @other, body: "<div>Je suis jeté</div>").trash!

    copy = todo.copy_to_list!(list, actor: @author, include_comments: true)
    body = copy.comments.map { |c| c.recordable.body.to_plain_text }
    assert_equal 1, body.size
    assert_match(/copié/, body.first)
  end

  # Un commentaire jeté restait lisible d'un lien PUBLIC — le trou le plus cher
  # de la série, parce qu'il sort du hub.
  test "un lien public n'expose plus un commentaire jeté" do
    board = Recording.compose!(bucket: @project, creator: @author, recordable: MessageBoard.new, title: "Annonces")
    message = Recording.compose!(bucket: @project, creator: @author, parent: board,
                                 recordable: Message.new(category: "Annonce"), title: "Bonjour")
    message.comment!(creator: @author, body: "<div>Public</div>")
    discarded = message.comment!(creator: @other, body: "<div>Secret</div>")
    discarded.trash!

    link = PublicLink.create!(recording: message, creator: @author, include_comments: true)
    refute_includes link.visible_comments.map(&:id), discarded.id
  end
end

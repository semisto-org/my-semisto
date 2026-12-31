require "test_helper"

# ISC-611 — mentionner quelqu'un dans les NOTES d'une tâche notifie, comme dans
# un commentaire (art. 1086). Le crochet vit au MODÈLE (`Todo#sync_note_mentions`)
# parce que les notes s'écrivent par plusieurs portes (création #598, édition
# inline, page tâche, spine API) : le test passe par la porte web et vérifie le
# diff complet — ajout notifié, retrait effacé, resauvegarde silencieuse.
class TodoNoteMentionsTest < ActionDispatch::IntegrationTest
  setup do
    @author = users(:one)
    @quoted = users(:two)
    @hub = hubs(:wallonie)
    sign_in_as @author
    post switch_hub_path(@hub)
    @project = Project.create!(hub: @hub, name: "Chantier", kind: "circle", creator: @author)
    [ @author, @quoted ].each { |u| @project.project_memberships.find_or_create_by!(user: u) }
    todoset = @project.install_tool!(kind: "todoset", name: "À faire", creator: @author).root_recording
    @list = Recording.compose!(bucket: @project, creator: @author, parent: todoset,
                               recordable: Todolist.new, title: "Liste")
    @todo = Recording.compose!(bucket: @project, creator: @author, parent: @list,
                               recordable: Todo.new, title: "Préparer le sol")
  end

  test "un @handle dans les notes crée la Mention, abonne et notifie le cité" do
    assert_difference -> { Mention.count }, 1 do
      patch todo_path(@todo), params: { todo: { notes: "Vu avec @#{@quoted.handle}, on plante jeudi" } }
    end
    mention = Mention.last
    assert_equal @todo, mention.mentionable
    assert_equal @quoted, mention.mentioned_user
    assert_equal @author, mention.mentioner
    assert @todo.subscriptions.exists?(user: @quoted), "le cité doit être abonné à la tâche"
    assert Notification.exists?(recipient: @quoted, recording: @todo, kind: "mention")
  end

  test "resauvegarder les mêmes notes ne re-notifie pas" do
    patch todo_path(@todo), params: { todo: { notes: "Vu avec @#{@quoted.handle}" } }
    assert_no_difference -> { Notification.where(recipient: @quoted, kind: "mention").count } do
      assert_no_difference -> { Mention.count } do
        patch todo_path(@todo), params: { todo: { notes: "Vu avec @#{@quoted.handle} — confirmé" } }
      end
    end
  end

  test "retirer le @handle des notes retire la Mention" do
    patch todo_path(@todo), params: { todo: { notes: "Vu avec @#{@quoted.handle}" } }
    assert_difference -> { Mention.count }, -1 do
      patch todo_path(@todo), params: { todo: { notes: "Vu — on plante jeudi" } }
    end
    assert_not Mention.exists?(mentionable: @todo, mentioned_user: @quoted)
  end

  test "s'auto-citer ne crée rien" do
    assert_no_difference -> { Mention.count } do
      patch todo_path(@todo), params: { todo: { notes: "Penser à moi : @#{@author.handle}" } }
    end
  end

  test "sans Current.user (import, job), la sauvegarde reste silencieuse" do
    todo = @todo.recordable
    Current.reset
    assert_no_difference -> { Mention.count } do
      todo.update!(notes: "Repris du legacy — @#{@quoted.handle}")
    end
  end
end

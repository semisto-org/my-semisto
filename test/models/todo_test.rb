require "test_helper"

class TodoTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @user = users(:one)
    @project = Project.create!(hub: @hub, name: "P", kind: "circle", creator: @user)
    @set = Recording.compose!(bucket: @project, creator: @user, recordable: Todoset.new, title: "To-dos")
    @list = Recording.compose!(bucket: @project, creator: @user, parent: @set, recordable: Todolist.new, title: "Sprint")
  end

  test "create a todo and complete it" do
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @list, recordable: Todo.new(due_on: Date.current), title: "Planter le sureau")
    assert_not todo.recordable.completed?
    todo.recordable.complete!(by: @user)
    assert todo.recordable.reload.completed?
    assert_equal @user, todo.recordable.completer
    assert Event.exists?(target: todo, action: "completed")
  end

  test "a todo supports multiple assignees" do
    todo = Recording.compose!(bucket: @project, creator: @user, parent: @list, recordable: Todo.new, title: "X")
    todo.recordable.assignees << users(:two)
    todo.recordable.assignees << @user
    assert_equal 2, todo.recordable.assignees.count
  end
end

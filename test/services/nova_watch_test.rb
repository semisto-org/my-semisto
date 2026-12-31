require "test_helper"

# Veille de Nova : le lundi, elle relit les projets qui l'ont activée et ne
# parle que si quelque chose coince.
class NovaWatchTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  MONDAY = Date.new(2026, 10, 12)

  setup do
    @hub = hubs(:wallonie)
    @owner = users(:one)
    @colleague = users(:two)
    @project = Project.create!(hub: @hub, name: "Verger d'Erpent", kind: "design", creator: @owner, nova_watch: true)
    @project.project_memberships.find_or_create_by!(user: @owner)
    @project.project_memberships.find_or_create_by!(user: @colleague)
    @project.project_memberships.find_or_create_by!(user: User.nova)
    set = @project.install_tool!(kind: "todoset", name: "To-dos", creator: @owner).root_recording
    @list = Recording.compose!(bucket: @project, creator: @owner, parent: set, recordable: Todolist.new, title: "Chantier")
    @board = @project.install_tool!(kind: "message_board", creator: @owner).root_recording
  end

  def todo!(title, due_on:, completed: false, assignees: [])
    rec = Recording.compose!(bucket: @project, creator: @owner, parent: @list,
                             recordable: Todo.new(due_on: due_on, completed: completed), title: title)
    rec.recordable.assignee_ids = assignees.map(&:id) if assignees.any?
    rec
  end

  def message!(title, body:, at:)
    rec = Message.post!(@board, creator: @colleague, title: title, body: body, notify: "none")
    rec.update_columns(created_at: at, updated_at: at)
    rec
  end

  def watch = NovaWatch.new(@project, today: MONDAY)

  test "rien qui coince : pas de modèle, pas de message" do
    todo!("Pailler", due_on: MONDAY + 3)
    calls = 0
    stub_singleton(NovaBrain, :respond, ->(**) { calls += 1; "jamais" }) do
      assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
        assert_nil watch.run!
      end
    end
    assert_equal 0, calls, "le silence ne coûte rien : aucun appel au modèle"
    assert @project.reload.nova_watch_ran_at, "le passage est noté même quand il n'y a rien à dire"
  end

  test "les tâches en retard sont relevées, avec leur responsable ou son absence" do
    todo!("Commander les plants", due_on: MONDAY - 5, assignees: [ @colleague ])
    todo!("Tailler la haie", due_on: MONDAY - 1)
    todo!("Déjà fait", due_on: MONDAY - 9, completed: true)

    done = watch.facts
    assert_match "En retard (2)", done
    assert_match "« Commander les plants »", done
    assert_match "assignée à #{@colleague.display_name}", done
    assert_match "« Tailler la haie »", done
    assert_match "sans responsable", done
    assert_no_match "Déjà fait", done
  end

  test "une question sans réponse est relevée ; une question commentée ne l'est pas" do
    message!("Qui vient au chantier samedi ?", body: "Il faut deux personnes.", at: MONDAY - 4)
    answered = message!("On garde les merisiers ?", body: "", at: MONDAY - 5)
    answered.comment!(creator: @owner, body: "Oui.")
    message!("Plan v2 en ligne", body: "Pour info.", at: MONDAY - 4)
    message!("Trop récente ?", body: "", at: MONDAY)

    titles = watch.signals.unanswered.map { |i| i[:title] }
    assert_equal [ "Qui vient au chantier samedi ?" ], titles
  end

  test "un projet endormi avec du travail ouvert est relevé" do
    rec = todo!("Pailler", due_on: nil)
    Recording.where(bucket: @project).update_all(updated_at: MONDAY - 30)
    assert_equal (MONDAY - 30), watch.signals.dormant_since
    rec.recordable.update!(completed: true)
    assert_nil watch.signals.dormant_since, "sans travail ouvert, un projet calme n'est pas endormi"
  end

  test "quand il y a quelque chose, Nova rédige et poste sur le tableau de messages" do
    todo!("Commander les plants", due_on: MONDAY - 5, assignees: [ @colleague ])
    received = nil
    stub_singleton(NovaBrain, :respond, ->(**kw) { received = kw; "Les plants ne sont pas commandés. @#{@colleague.first_name}, tu reprends ?" }) do
      message = watch.run!
      assert message
      assert_equal User.nova, message.creator
      assert_equal @board, message.parent
      assert_match "Veille de Nova, semaine du 12 octobre 2026", message.title
      assert_match "plants ne sont pas commandés", message.recordable.body.to_plain_text
    end
    assert_match "Commander les plants", received[:context]
    assert_equal NovaWatch::RULES, received[:extra_system]
    assert_kind_of NovaWatch::ReadOnlyTools, received[:tools]
  ensure
    received&.dig(:tools)&.close
  end

  test "Nova peut juger que rien ne mérite d'être dit, et une panne ne poste rien" do
    todo!("Commander les plants", due_on: MONDAY - 5)
    [ NovaBrain::SILENCE, NovaBrain::PLACEHOLDER, I18n.t("nova.failure.generic") ].each do |answer|
      stub_singleton(NovaBrain, :respond, ->(**) { answer }) do
        assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
          assert_nil watch.run!
        end
      end
    end
  end

  test "pendant la veille, Nova n'a que ses outils de lecture" do
    tools = NovaWatch::ReadOnlyTools.new(NovaTools.new(hub: @hub, project: @project, actor: User.nova))
    names = tools.definitions.map { |d| d[:name] }
    assert_includes names, "list_todos"
    assert_includes names, "api_read"
    assert_empty names & %w[create_todo complete_todo update_todo create_document api_write propose_knowledge]
    assert_no_difference -> { Recording.count } do
      assert_match "lecture seule", tools.execute("create_todo", { "project_id" => @project.id, "title" => "x" })
    end
  ensure
    tools&.close
  end

  test "seuls les projets qui l'ont activée, au plus une fois par semaine" do
    without = Project.create!(hub: @hub, name: "Sans veille", kind: "circle", creator: @owner)
    assert_includes NovaWatch.due, @project
    assert_not_includes NovaWatch.due, without

    @project.update_columns(nova_watch_ran_at: 2.days.ago)
    assert_not_includes NovaWatch.due, @project, "un rejeu dans la semaine ne reposte rien"
    @project.update_columns(nova_watch_ran_at: 7.days.ago)
    assert_includes NovaWatch.due, @project
  end

  test "le job distribue un job par projet à relire" do
    assert_enqueued_with(job: NovaWatchJob, args: [ @project.id ]) do
      NovaWatchJob.perform_now
    end
  end
end

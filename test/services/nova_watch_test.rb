require "test_helper"

# Veille de Nova : le lundi, elle relit les projets qui l'ont activée et ne
# parle que si quelque chose coince.
class NovaWatchTest < ActiveSupport::TestCase
  include ActiveJob::TestHelper

  LUNDI = Date.new(2026, 10, 12)

  setup do
    @hub = hubs(:wallonie)
    @owner = users(:one)
    @collegue = users(:two)
    @project = Project.create!(hub: @hub, name: "Verger d'Erpent", kind: "design", creator: @owner, nova_watch: true)
    @project.project_memberships.find_or_create_by!(user: @owner)
    @project.project_memberships.find_or_create_by!(user: @collegue)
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
    rec = Message.post!(@board, creator: @collegue, title: title, body: body, notify: "none")
    rec.update_columns(created_at: at, updated_at: at)
    rec
  end

  def watch = NovaWatch.new(@project, today: LUNDI)

  test "rien qui coince : pas de modèle, pas de message" do
    todo!("Pailler", due_on: LUNDI + 3)
    appels = 0
    stub_singleton(NovaBrain, :respond, ->(**) { appels += 1; "jamais" }) do
      assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
        assert_nil watch.run!
      end
    end
    assert_equal 0, appels, "le silence ne coûte rien : aucun appel au modèle"
    assert @project.reload.nova_watch_ran_at, "le passage est noté même quand il n'y a rien à dire"
  end

  test "les tâches en retard sont relevées, avec leur responsable ou son absence" do
    todo!("Commander les plants", due_on: LUNDI - 5, assignees: [ @collegue ])
    todo!("Tailler la haie", due_on: LUNDI - 1)
    todo!("Déjà fait", due_on: LUNDI - 9, completed: true)

    faits = watch.facts
    assert_match "En retard (2)", faits
    assert_match "« Commander les plants »", faits
    assert_match "assignée à #{@collegue.display_name}", faits
    assert_match "« Tailler la haie »", faits
    assert_match "sans responsable", faits
    assert_no_match "Déjà fait", faits
  end

  test "une question sans réponse est relevée ; une question commentée ne l'est pas" do
    message!("Qui vient au chantier samedi ?", body: "Il faut deux personnes.", at: LUNDI - 4)
    repondue = message!("On garde les merisiers ?", body: "", at: LUNDI - 5)
    repondue.comment!(creator: @owner, body: "Oui.")
    message!("Plan v2 en ligne", body: "Pour info.", at: LUNDI - 4)
    message!("Trop récente ?", body: "", at: LUNDI)

    titres = watch.signals.unanswered.map { |i| i[:title] }
    assert_equal [ "Qui vient au chantier samedi ?" ], titres
  end

  test "un projet endormi avec du travail ouvert est relevé" do
    rec = todo!("Pailler", due_on: nil)
    Recording.where(bucket: @project).update_all(updated_at: LUNDI - 30)
    assert_equal (LUNDI - 30), watch.signals.dormant_since
    rec.recordable.update!(completed: true)
    assert_nil watch.signals.dormant_since, "sans travail ouvert, un projet calme n'est pas endormi"
  end

  test "quand il y a quelque chose, Nova rédige et poste sur le tableau de messages" do
    todo!("Commander les plants", due_on: LUNDI - 5, assignees: [ @collegue ])
    recu = nil
    stub_singleton(NovaBrain, :respond, ->(**kw) { recu = kw; "Les plants ne sont pas commandés. @#{@collegue.first_name}, tu reprends ?" }) do
      message = watch.run!
      assert message
      assert_equal User.nova, message.creator
      assert_equal @board, message.parent
      assert_match "Veille de Nova — semaine du 12 octobre 2026", message.title
      assert_match "plants ne sont pas commandés", message.recordable.body.to_plain_text
    end
    assert_match "Commander les plants", recu[:context]
    assert_equal NovaWatch::RULES, recu[:extra_system]
    assert_kind_of NovaWatch::ReadOnlyTools, recu[:tools]
  ensure
    recu&.dig(:tools)&.close
  end

  test "Nova peut juger que rien ne mérite d'être dit, et une panne ne poste rien" do
    todo!("Commander les plants", due_on: LUNDI - 5)
    [ NovaBrain::SILENCE, NovaBrain::PLACEHOLDER, I18n.t("nova.failure.generic") ].each do |reponse|
      stub_singleton(NovaBrain, :respond, ->(**) { reponse }) do
        assert_no_difference -> { Recording.where(recordable_type: "Message").count } do
          assert_nil watch.run!
        end
      end
    end
  end

  test "pendant la veille, Nova n'a que ses outils de lecture" do
    outils = NovaWatch::ReadOnlyTools.new(NovaTools.new(hub: @hub, project: @project, actor: User.nova))
    noms = outils.definitions.map { |d| d[:name] }
    assert_includes noms, "list_todos"
    assert_includes noms, "api_read"
    assert_empty noms & %w[create_todo complete_todo update_todo create_document api_write propose_knowledge]
    assert_no_difference -> { Recording.count } do
      assert_match "lecture seule", outils.execute("create_todo", { "project_id" => @project.id, "title" => "x" })
    end
  ensure
    outils&.close
  end

  test "seuls les projets qui l'ont activée, au plus une fois par semaine" do
    sans = Project.create!(hub: @hub, name: "Sans veille", kind: "circle", creator: @owner)
    assert_includes NovaWatch.due, @project
    assert_not_includes NovaWatch.due, sans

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

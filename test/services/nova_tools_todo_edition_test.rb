require "test_helper"

# #1130 — Nova REFERME ce qu'elle ouvre.
#
# Elle savait créer une tâche et rien d'autre : ni la cocher, ni la corriger, ni
# la réassigner. Ce banc tient les deux gestes manquants, et surtout leurs
# REFUS — un id d'un autre hub, un id d'un projet qu'elle ne voit pas, un email
# qui n'est pas membre. Ce qu'on protège ici n'est pas la fonctionnalité : c'est
# qu'un refus se DISE, en français, au lieu d'être raconté comme un succès.
class NovaToolsTodoEditionTest < ActiveSupport::TestCase
  setup do
    @hub = hubs(:wallonie)
    @other = hubs(:catalunya)
    @owner = users(:one)
    @autre_membre = users(:two)
    @nova = User.nova
    @project = Project.create!(hub: @hub, name: "Jardin-forêt test", kind: "design", creator: @owner)
    @project.project_memberships.find_or_create_by!(user: @nova)
    @project.project_memberships.find_or_create_by!(user: @owner)
    @project.project_memberships.find_or_create_by!(user: @autre_membre)
    @tools = NovaTools.new(hub: @hub, project: @project, actor: @nova)
  end

  # ── Cocher, et rouvrir ─────────────────────────────────────────────────────

  test "complete_todo marque la tâche terminée, au nom de Nova et dans l'activité" do
    task = creer_tache("Planter les framboisiers")

    result = @tools.execute("complete_todo", { "recording_id" => task.id })

    assert_match(/Tâche terminée/, result)
    assert task.recordable.reload.completed?
    assert_equal @nova, task.recordable.completer
    assert Event.exists?(target: task, actor: @nova, action: "completed")
  end

  test "complete_todo avec completed=false rouvre la tâche et le dit dans l'activité" do
    task = creer_tache("Arroser")
    @tools.execute("complete_todo", { "recording_id" => task.id })

    result = @tools.execute("complete_todo", { "recording_id" => task.id, "completed" => false })

    assert_match(/rouverte/, result)
    assert_not task.recordable.reload.completed?
    assert_nil task.recordable.completer
    assert Event.exists?(target: task, actor: @nova, action: "reopened")
  end

  test "complete_todo ne ment pas quand il n'y a rien à faire" do
    task = creer_tache("Pailler")

    assert_match(/n'était pas terminée/,
                 @tools.execute("complete_todo", { "recording_id" => task.id, "completed" => false }))
    @tools.execute("complete_todo", { "recording_id" => task.id })
    assert_match(/déjà terminée/, @tools.execute("complete_todo", { "recording_id" => task.id }))
  end

  # ── Les gardes de la spine ─────────────────────────────────────────────────

  test "complete_todo refuse une tâche d'un AUTRE hub" do
    foreign = tache_dans_un_autre_hub

    result = @tools.execute("complete_todo", { "recording_id" => foreign.id })

    assert_match(/introuvable ou hors de ton accès/, result)
    assert_not foreign.recordable.reload.completed?, "aucune fuite inter-hubs, même en écriture"
  end

  test "complete_todo refuse une tâche que Nova ne voit pas dans son hub" do
    invisible = tache_invisible_du_hub

    result = @tools.execute("complete_todo", { "recording_id" => invisible.id })

    assert_match(/introuvable ou hors de ton accès/, result)
    assert_not invisible.recordable.reload.completed?
  end

  test "update_todo refuse une tâche d'un AUTRE hub" do
    foreign = tache_dans_un_autre_hub

    result = @tools.execute("update_todo", { "recording_id" => foreign.id, "title" => "Détourné" })

    assert_match(/introuvable ou hors de ton accès/, result)
    assert_not_equal "Détourné", foreign.reload.title
  end

  test "update_todo refuse une tâche que Nova ne voit pas dans son hub" do
    invisible = tache_invisible_du_hub

    result = @tools.execute("update_todo", { "recording_id" => invisible.id, "title" => "Détourné" })

    assert_match(/introuvable ou hors de ton accès/, result)
    assert_not_equal "Détourné", invisible.reload.title
  end

  # ── Modifier ───────────────────────────────────────────────────────────────

  test "update_todo change l'intitulé, l'échéance et la personne assignée" do
    task = creer_tache("Planter")

    result = @tools.execute("update_todo", {
      "recording_id" => task.id, "title" => "Planter les pommiers",
      "due_on" => "2026-11-15", "assignee_email" => @owner.email_address
    })

    assert_match(/mise à jour/, result)
    assert_equal "Planter les pommiers", task.reload.title
    assert_equal Date.new(2026, 11, 15), task.recordable.reload.due_on
    assert_equal [ @owner ], task.recordable.assignees.to_a
    assert Event.exists?(target: task, actor: @nova, action: "updated")
  end

  test "update_todo réassigne d'une personne à une autre" do
    task = creer_tache("Tailler", assignee_email: @owner.email_address)

    @tools.execute("update_todo", { "recording_id" => task.id, "assignee_email" => @autre_membre.email_address })

    assert_equal [ @autre_membre ], task.recordable.reload.assignees.to_a
  end

  test "update_todo retire l'échéance et l'assignation sur chaîne vide" do
    task = creer_tache("Semer", assignee_email: @owner.email_address, due_on: "2026-10-01")

    result = @tools.execute("update_todo", { "recording_id" => task.id, "due_on" => "", "assignee_email" => "" })

    assert_match(/échéance retirée/, result)
    assert_match(/assignation retirée/, result)
    assert_nil task.recordable.reload.due_on
    assert_empty task.recordable.assignees
  end

  test "update_todo refuse d'assigner quelqu'un qui n'est pas membre du projet" do
    task = creer_tache("Bêcher")
    outside = User.create!(email_address: "dehors-1130@example.org", first_name: "Dehors",
                          password: "motdepasse-solide")

    result = @tools.execute("update_todo", { "recording_id" => task.id, "assignee_email" => outside.email_address })

    assert_match(/n'est pas membre/, result)
    assert_empty task.recordable.reload.assignees
  end

  test "update_todo refuse une échéance illisible sans rien modifier" do
    task = creer_tache("Butter")

    result = @tools.execute("update_todo", {
      "recording_id" => task.id, "due_on" => "pas une date du tout",
      "assignee_email" => @owner.email_address
    })

    assert_match(/Échéance illisible/, result)
    assert_nil task.recordable.reload.due_on
    assert_empty task.recordable.assignees, "un refus arrête tout : pas de tâche modifiée à moitié"
  end

  test "update_todo refuse un intitulé vide" do
    task = creer_tache("Récolter")

    assert_match(/ne peut pas être vide/,
                 @tools.execute("update_todo", { "recording_id" => task.id, "title" => "  " }))
    assert_equal "Récolter", task.reload.title
  end

  test "update_todo sans aucun champ le dit plutôt que d'inventer un succès" do
    task = creer_tache("Désherber")

    result = @tools.execute("update_todo", { "recording_id" => task.id })

    assert_match(/Rien à modifier/, result)
    assert_not Event.exists?(target: task, actor: @nova, action: "updated")
  end

  # ── Le chaînage : list_todos donne l'id que les deux outils attendent ───────

  test "list_todos rend l'id de chaque tâche" do
    task = creer_tache("Composter")

    assert_match(/##{task.id} Composter/, @tools.execute("list_todos", { "project_id" => @project.id }))
  end

  test "les deux outils sont déclarés au modèle" do
    names = @tools.definitions.map { |d| d[:name] }
    assert_includes names, "complete_todo"
    assert_includes names, "update_todo"
  end

  private

  def creer_tache(title, assignee_email: nil, due_on: nil)
    @tools.execute("create_todo", { "project_id" => @project.id, "title" => title,
                                    "assignee_email" => assignee_email, "due_on" => due_on }.compact)
    Recording.where(recordable_type: "Todo", bucket_id: @project.id).order(:created_at).last
  end

  # Un hub où Nova est membre du projet : seule l'ISOLATION doit la refuser.
  def tache_dans_un_autre_hub
    project = Project.create!(hub: @other, name: "Autre hub", kind: "design", creator: @owner)
    project.project_memberships.find_or_create_by!(user: @nova)
    Recording.compose!(bucket: project, creator: @owner, recordable: Todo.new, title: "Tâche catalane")
  end

  # Même hub, projet `invite_only` dont Nova n'est pas membre.
  def tache_invisible_du_hub
    project = Project.create!(hub: @hub, name: "Cercle privé", kind: "circle", creator: @owner)
    project.project_memberships.where(user: @nova).destroy_all
    Recording.compose!(bucket: project, creator: @owner, recordable: Todo.new, title: "Tâche privée")
  end
end

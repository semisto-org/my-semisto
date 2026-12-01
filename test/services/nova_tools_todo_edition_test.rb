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
    tache = creer_tache("Planter les framboisiers")

    resultat = @tools.execute("complete_todo", { "recording_id" => tache.id })

    assert_match(/Tâche terminée/, resultat)
    assert tache.recordable.reload.completed?
    assert_equal @nova, tache.recordable.completer
    assert Event.exists?(target: tache, actor: @nova, action: "completed")
  end

  test "complete_todo avec completed=false rouvre la tâche et le dit dans l'activité" do
    tache = creer_tache("Arroser")
    @tools.execute("complete_todo", { "recording_id" => tache.id })

    resultat = @tools.execute("complete_todo", { "recording_id" => tache.id, "completed" => false })

    assert_match(/rouverte/, resultat)
    assert_not tache.recordable.reload.completed?
    assert_nil tache.recordable.completer
    assert Event.exists?(target: tache, actor: @nova, action: "reopened")
  end

  test "complete_todo ne ment pas quand il n'y a rien à faire" do
    tache = creer_tache("Pailler")

    assert_match(/n'était pas terminée/,
                 @tools.execute("complete_todo", { "recording_id" => tache.id, "completed" => false }))
    @tools.execute("complete_todo", { "recording_id" => tache.id })
    assert_match(/déjà terminée/, @tools.execute("complete_todo", { "recording_id" => tache.id }))
  end

  # ── Les gardes de la spine ─────────────────────────────────────────────────

  test "complete_todo refuse une tâche d'un AUTRE hub" do
    etrangere = tache_dans_un_autre_hub

    resultat = @tools.execute("complete_todo", { "recording_id" => etrangere.id })

    assert_match(/introuvable ou hors de ton accès/, resultat)
    assert_not etrangere.recordable.reload.completed?, "aucune fuite inter-hubs, même en écriture"
  end

  test "complete_todo refuse une tâche que Nova ne voit pas dans son hub" do
    invisible = tache_invisible_du_hub

    resultat = @tools.execute("complete_todo", { "recording_id" => invisible.id })

    assert_match(/introuvable ou hors de ton accès/, resultat)
    assert_not invisible.recordable.reload.completed?
  end

  test "update_todo refuse une tâche d'un AUTRE hub" do
    etrangere = tache_dans_un_autre_hub

    resultat = @tools.execute("update_todo", { "recording_id" => etrangere.id, "title" => "Détourné" })

    assert_match(/introuvable ou hors de ton accès/, resultat)
    assert_not_equal "Détourné", etrangere.reload.title
  end

  test "update_todo refuse une tâche que Nova ne voit pas dans son hub" do
    invisible = tache_invisible_du_hub

    resultat = @tools.execute("update_todo", { "recording_id" => invisible.id, "title" => "Détourné" })

    assert_match(/introuvable ou hors de ton accès/, resultat)
    assert_not_equal "Détourné", invisible.reload.title
  end

  # ── Modifier ───────────────────────────────────────────────────────────────

  test "update_todo change l'intitulé, l'échéance et la personne assignée" do
    tache = creer_tache("Planter")

    resultat = @tools.execute("update_todo", {
      "recording_id" => tache.id, "title" => "Planter les pommiers",
      "due_on" => "2026-11-15", "assignee_email" => @owner.email_address
    })

    assert_match(/mise à jour/, resultat)
    assert_equal "Planter les pommiers", tache.reload.title
    assert_equal Date.new(2026, 11, 15), tache.recordable.reload.due_on
    assert_equal [ @owner ], tache.recordable.assignees.to_a
    assert Event.exists?(target: tache, actor: @nova, action: "updated")
  end

  test "update_todo réassigne d'une personne à une autre" do
    tache = creer_tache("Tailler", assignee_email: @owner.email_address)

    @tools.execute("update_todo", { "recording_id" => tache.id, "assignee_email" => @autre_membre.email_address })

    assert_equal [ @autre_membre ], tache.recordable.reload.assignees.to_a
  end

  test "update_todo retire l'échéance et l'assignation sur chaîne vide" do
    tache = creer_tache("Semer", assignee_email: @owner.email_address, due_on: "2026-10-01")

    resultat = @tools.execute("update_todo", { "recording_id" => tache.id, "due_on" => "", "assignee_email" => "" })

    assert_match(/échéance retirée/, resultat)
    assert_match(/assignation retirée/, resultat)
    assert_nil tache.recordable.reload.due_on
    assert_empty tache.recordable.assignees
  end

  test "update_todo refuse d'assigner quelqu'un qui n'est pas membre du projet" do
    tache = creer_tache("Bêcher")
    dehors = User.create!(email_address: "dehors-1130@example.org", first_name: "Dehors",
                          password: "motdepasse-solide")

    resultat = @tools.execute("update_todo", { "recording_id" => tache.id, "assignee_email" => dehors.email_address })

    assert_match(/n'est pas membre/, resultat)
    assert_empty tache.recordable.reload.assignees
  end

  test "update_todo refuse une échéance illisible sans rien modifier" do
    tache = creer_tache("Butter")

    resultat = @tools.execute("update_todo", {
      "recording_id" => tache.id, "due_on" => "pas une date du tout",
      "assignee_email" => @owner.email_address
    })

    assert_match(/Échéance illisible/, resultat)
    assert_nil tache.recordable.reload.due_on
    assert_empty tache.recordable.assignees, "un refus arrête tout : pas de tâche modifiée à moitié"
  end

  test "update_todo refuse un intitulé vide" do
    tache = creer_tache("Récolter")

    assert_match(/ne peut pas être vide/,
                 @tools.execute("update_todo", { "recording_id" => tache.id, "title" => "  " }))
    assert_equal "Récolter", tache.reload.title
  end

  test "update_todo sans aucun champ le dit plutôt que d'inventer un succès" do
    tache = creer_tache("Désherber")

    resultat = @tools.execute("update_todo", { "recording_id" => tache.id })

    assert_match(/Rien à modifier/, resultat)
    assert_not Event.exists?(target: tache, actor: @nova, action: "updated")
  end

  # ── Le chaînage : list_todos donne l'id que les deux outils attendent ───────

  test "list_todos rend l'id de chaque tâche" do
    tache = creer_tache("Composter")

    assert_match(/##{tache.id} Composter/, @tools.execute("list_todos", { "project_id" => @project.id }))
  end

  test "les deux outils sont déclarés au modèle" do
    noms = @tools.definitions.map { |d| d[:name] }
    assert_includes noms, "complete_todo"
    assert_includes noms, "update_todo"
  end

  private

  def creer_tache(titre, assignee_email: nil, due_on: nil)
    @tools.execute("create_todo", { "project_id" => @project.id, "title" => titre,
                                    "assignee_email" => assignee_email, "due_on" => due_on }.compact)
    Recording.where(recordable_type: "Todo", bucket_id: @project.id).order(:created_at).last
  end

  # Un hub où Nova est membre du projet : seule l'ISOLATION doit la refuser.
  def tache_dans_un_autre_hub
    projet = Project.create!(hub: @other, name: "Autre hub", kind: "design", creator: @owner)
    projet.project_memberships.find_or_create_by!(user: @nova)
    Recording.compose!(bucket: projet, creator: @owner, recordable: Todo.new, title: "Tâche catalane")
  end

  # Même hub, projet `invite_only` dont Nova n'est pas membre.
  def tache_invisible_du_hub
    projet = Project.create!(hub: @hub, name: "Cercle privé", kind: "circle", creator: @owner)
    projet.project_memberships.where(user: @nova).destroy_all
    Recording.compose!(bucket: projet, creator: @owner, recordable: Todo.new, title: "Tâche privée")
  end
end

require "test_helper"

class ProjectTest < ActiveSupport::TestCase
  test "a valid project" do
    p = Project.new(hub: hubs(:wallonie), name: "Jardin-forêt école", kind: "design", creator: users(:one))
    assert p.valid?
  end

  test "kind must be one of the allowed kinds" do
    p = Project.new(hub: hubs(:wallonie), name: "X", kind: "bogus", creator: users(:one))
    assert_not p.valid?
  end

  test "in_hub scope isolates projects by hub" do
    a = Project.create!(hub: hubs(:wallonie), name: "A", kind: "circle", creator: users(:one))
    b = Project.create!(hub: hubs(:catalunya), name: "B", kind: "circle", creator: users(:one))
    assert_includes Project.in_hub(hubs(:wallonie)), a
    assert_not_includes Project.in_hub(hubs(:wallonie)), b
  end

  # ISC-83 — Nova is auto-added as a member of every project at creation.
  test "Nova is auto-added as a project member on creation" do
    p = Project.create!(hub: hubs(:wallonie), name: "Nouveau cercle", kind: "circle", creator: users(:one))
    assert_includes p.members, User.nova
  end

  # ISC-83 — an admin can remove Nova and she stays removed (callback only on create).
  test "Nova can be removed from a project and stays removed" do
    p = Project.create!(hub: hubs(:wallonie), name: "Sans Nova", kind: "circle", creator: users(:one))
    p.project_memberships.where(user: User.nova).destroy_all
    assert_not_includes p.reload.members, User.nova
  end

  # Phase 6b.2 — type d'activité + lieu : FK optionnelle, isolation hub au modèle.
  test "training_type et training_location sont optionnels" do
    p = Project.new(hub: hubs(:wallonie), name: "Sans référentiel", kind: "academy", creator: users(:one))
    assert p.valid?
    assert_nil p.training_type
    assert_nil p.training_location
  end

  test "accepte un type et un lieu du MÊME hub" do
    type = hubs(:wallonie).training_types.create!(name: "Stage", color: "#22C55E")
    location = hubs(:wallonie).training_locations.create!(name: "Ferme des 4 Sources")
    p = Project.new(hub: hubs(:wallonie), name: "Taille douce", kind: "academy",
                    creator: users(:one), training_type: type, training_location: location)
    assert p.valid?
  end

  test "refuse un type d'un AUTRE hub (isolation stricte au modèle)" do
    foreign_type = hubs(:catalunya).training_types.create!(name: "Curs", color: "#3B82F6")
    p = Project.new(hub: hubs(:wallonie), name: "Taille douce", kind: "academy",
                    creator: users(:one), training_type: foreign_type)
    assert_not p.valid?
    assert_includes p.errors[:base].to_sentence, "hub"
  end

  test "refuse un lieu d'un AUTRE hub (isolation stricte au modèle)" do
    foreign_location = hubs(:catalunya).training_locations.create!(name: "Mas d'Osor")
    p = Project.new(hub: hubs(:wallonie), name: "Taille douce", kind: "academy",
                    creator: users(:one), training_location: foreign_location)
    assert_not p.valid?
    assert_includes p.errors[:base].to_sentence, "hub"
  end

  test "supprimer un type détache les activités (nullify), sans bloquer" do
    type = hubs(:wallonie).training_types.create!(name: "Stage", color: "#22C55E")
    p = Project.create!(hub: hubs(:wallonie), name: "Taille douce", kind: "academy",
                        creator: users(:one), training_type: type)
    assert_nothing_raised { type.destroy! }
    assert_nil p.reload.training_type_id
  end

  # ── #995 — « activité annulée », une seule définition ───────────────────────
  test "academy_cancelled ne retient que les activités Academy annulées" do
    hub = hubs(:wallonie)
    annulee = Project.create!(hub: hub, name: "Cursus annulé", kind: "academy",
                              academy_status: "cancelled", creator: users(:one))
    vivante = Project.create!(hub: hub, name: "Cursus vivant", kind: "academy",
                              academy_status: "confirmed", creator: users(:one))
    # Un projet ordinaire porte le défaut de colonne de `academy_status` : il
    # n'est jamais « annulé » au sens Academy, quoi que dise la colonne.
    ordinaire = Project.create!(hub: hub, name: "Cercle IT", kind: "circle", creator: users(:one))
    ordinaire.update_column(:academy_status, "cancelled")

    assert_equal [ annulee.id ], Project.academy_cancelled.where(id: [ annulee, vivante, ordinaire ]).pluck(:id)
    assert_equal [ vivante.id, ordinaire.id ].sort,
                 Project.not_academy_cancelled.where(id: [ annulee, vivante, ordinaire ]).pluck(:id).sort

    assert_predicate annulee, :academy_cancelled?
    assert_not vivante.academy_cancelled?
    assert_not ordinaire.reload.academy_cancelled?
  end

  test "Recording.not_in_cancelled_activity écarte les recordings d'une activité annulée" do
    hub = hubs(:wallonie)
    annulee = Project.create!(hub: hub, name: "Annulé", kind: "academy",
                              academy_status: "cancelled", creator: users(:one))
    vivante = Project.create!(hub: hub, name: "Vivant", kind: "academy",
                              academy_status: "confirmed", creator: users(:one))
    ids = [ annulee, vivante ].map do |activity|
      schedule = activity.install_tool!(kind: "schedule", name: "Calendrier", creator: users(:one)).root_recording
      Recording.compose!(bucket: activity, creator: users(:one), parent: schedule,
                         recordable: ScheduleEntry.new(starts_at: 3.days.from_now), title: "Séance #{activity.name}").id
    end

    kept = Recording.not_in_cancelled_activity.where(id: ids).pluck(:id)
    assert_equal [ ids.last ], kept

    # Filtrer, jamais supprimer : l'annulation levée, le recording revient.
    annulee.update!(academy_status: "confirmed")
    assert_equal ids.sort, Recording.not_in_cancelled_activity.where(id: ids).pluck(:id).sort
  end

  # Regression: a project with installed tools (whose root_recordings are FK'd)
  # must destroy cleanly — the tools->recordings FK now NULLIFYs on delete.
  test "a project with tools can be destroyed without a foreign-key violation" do
    p = Project.create!(hub: hubs(:wallonie), name: "À supprimer", kind: "circle", creator: users(:one))
    p.install_tool!(kind: "message_board", name: "Annonces", creator: users(:one))
    p.install_tool!(kind: "todoset", name: "To-dos", creator: users(:one))
    assert_nothing_raised { p.destroy! }
    assert_not Project.exists?(p.id)
  end

  # Michael, 2026-10-31 — qui peut-on désigner (assigner, prévenir) ?
  test "assignable_users : les membres sur invitation, tout le hub sur un projet ouvert" do
    hub = hubs(:wallonie)
    dehors = users(:two)
    Membership.find_or_create_by!(hub: hub, user: dehors)
    p = Project.create!(hub: hub, name: "Pépinière", kind: "circle", creator: users(:one))
    p.project_memberships.create!(user: users(:one))

    assert_includes p.assignable_users, users(:one)
    assert_not_includes p.assignable_users, dehors

    p.update!(access: "all_access")
    assert_includes p.assignable_users, dehors
    assert_equal hub.users.count, p.assignable_users.count
  end
end

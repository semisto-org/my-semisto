require "test_helper"

# T5 Réunions (ISC-813/814) — le relevé d'actions au MODÈLE : validations
# (texte requis, porteur humain du hub — #876), « réglé en séance » idempotent,
# diffusion à chaque mutation (D6), et surtout LA PROMOTION : le projet cible
# est borné AU MODÈLE aux accès du promoteur — ni l'API ni la console ne
# contournent la règle —, le to-do né est un VRAI recordable de la spine, le
# lien est bidirectionnel, et l'échéance reste VIDE tant qu'on ne la donne pas.
class MeetingActionTest < ActiveSupport::TestCase
  include ActionCable::TestHelper

  setup do
    @orga = users(:one)      # admin du hub — voit tout
    @lecteur = users(:two)   # membre simple — c'est LUI qui borne les tests d'accès
    @hub = hubs(:wallonie)
    @project = Project.create!(hub: @hub, name: "Coordination", kind: "circle", creator: @orga)
    [ @orga, @lecteur ].each { |u| @project.project_memberships.create!(user: u) }
    @schedule = @project.install_tool!(kind: "schedule", name: "Calendrier", creator: @orga).root_recording
    @recording = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: 7.days.from_now.change(hour: 9, min: 30),
                                    ends_at: 7.days.from_now.change(hour: 16, min: 30)),
      title: "Semisto Day — automne")
    @entry = @recording.recordable
    @entry.designate_organizers!([ @orga.id ])
  end

  def flux_actions = Turbo::StreamsChannel.send(:stream_name_from, [ @entry, :actions ])

  # Un projet cible AVEC to-dos, accessible au lecteur (all_access).
  def projet_cible(name: "Pépinière-école", access: "all_access", membres: [])
    projet = Project.create!(hub: @hub, name: name, kind: "circle", creator: @orga, access: access)
    membres.each { |u| projet.project_memberships.create!(user: u) }
    todoset = projet.install_tool!(kind: "todoset", name: "To-dos", creator: @orga).root_recording
    liste = Recording.compose!(bucket: projet, creator: @orga, parent: todoset,
                               recordable: Todolist.new, title: "Aménagements")
    [ projet, liste ]
  end

  def creer!(attrs = {})
    @entry.meeting_actions.create!({ body: "Demander un second devis d'irrigation", created_by: @lecteur }.merge(attrs))
  end

  # ── Validations ─────────────────────────────────────────────────────────────

  test "le texte est requis" do
    action = @entry.meeting_actions.new(created_by: @lecteur)
    assert_not action.valid?
    assert action.errors[:body].any?
  end

  test "le porteur pressenti est un humain DU HUB — un id d'ailleurs est refusé au modèle" do
    etranger = User.create!(email_address: "ailleurs@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")

    action = @entry.meeting_actions.new(body: "Action forgée", created_by: @lecteur, owner_id: etranger.id)
    assert_not action.valid?
    assert action.errors[:owner].any?

    action.owner_id = @lecteur.id
    assert action.valid?, "un humain du hub est recevable comme porteur"
  end

  test "créateur et porteur sont deux références distinctes (ISC-813)" do
    action = creer!(owner: @orga)
    assert_equal @lecteur, action.created_by
    assert_equal @orga, action.owner
  end

  # ── Réglé en séance ────────────────────────────────────────────────────────

  test "settle!/unsettle! — idempotent, l'horodatage ne rajeunit pas" do
    action = creer!
    assert action.open?

    action.settle!
    premier = action.done_inline_at
    assert action.done_inline?

    travel 1.hour do
      action.settle!
      assert_equal premier, action.done_inline_at, "re-cocher ne rajeunit pas l'horodatage"
    end

    action.unsettle!
    assert_nil action.done_inline_at
    assert action.open?
  end

  # ── Live (D6) ──────────────────────────────────────────────────────────────

  test "création, édition, réglage et suppression diffusent la liste — UNE fois chacune" do
    action = nil
    assert_broadcasts flux_actions, 1 do
      action = creer!
    end
    assert_broadcasts flux_actions, 1 do
      action.update!(body: "Demander DEUX devis")
    end
    assert_broadcasts flux_actions, 1 do
      action.settle!
    end
    assert_broadcasts flux_actions, 1 do
      action.destroy!
    end
  end

  # ── Promotion (ISC-814) ────────────────────────────────────────────────────

  test "promote! crée un VRAI to-do spine dans la liste choisie, lié dans les deux sens" do
    projet, liste = projet_cible
    action = creer!(owner: @orga)

    recording = action.promote!(by: @lecteur, todolist_recording_id: liste.id, assignee_id: @orga.id)

    assert_equal "Todo", recording.recordable_type
    assert_equal projet, recording.bucket
    assert_equal liste, recording.parent
    assert_equal action.body, recording.title
    todo = recording.recordable
    assert_equal [ @orga.id ], todo.assignee_ids, "l'assigné voyage"
    assert_nil todo.due_on, "AUCUNE échéance inventée — vide par défaut"
    assert_equal recording.id, action.reload.todo_recording_id, "le lien aller"
    assert_includes todo.notes.body.to_html, schedule_entry_path_for_test,
      "le to-do garde la trace de sa réunion d'origine (lien retour)"
    assert recording.events.exists?(action: "created"), "le to-do né est journalisé comme un vrai"
  end

  test "promote! avec un project_id seul prend la première liste du projet" do
    projet, liste = projet_cible
    action = creer!

    recording = action.promote!(by: @lecteur, project_id: projet.id)
    assert_equal liste, recording.parent
  end

  test "promote! avec une date la pose — mais ne l'invente jamais" do
    _projet, liste = projet_cible
    action = creer!
    recording = action.promote!(by: @lecteur, todolist_recording_id: liste.id, due_on: "2026-10-15")
    assert_equal Date.new(2026, 10, 15), recording.recordable.due_on
  end

  test "promote! refuse un projet hors des accès du promoteur — la borne est AU MODÈLE" do
    _ferme, liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga ])
    action = creer!

    assert_raises(MeetingAction::ProjectOffLimits) do
      action.promote!(by: @lecteur, todolist_recording_id: liste_fermee.id)
    end
    assert_raises(MeetingAction::ProjectOffLimits) do
      action.promote!(by: @lecteur, project_id: liste_fermee.bucket_id)
    end
    assert_nil action.reload.todo_recording_id, "rien n'est né"
  end

  test "une action promue ne se re-promeut pas" do
    _projet, liste = projet_cible
    action = creer!
    action.promote!(by: @lecteur, todolist_recording_id: liste.id)

    assert_raises(MeetingAction::AlreadyPromoted) do
      action.promote!(by: @lecteur, todolist_recording_id: liste.id)
    end
  end

  test "promote! vers un projet sans todoset est un refus nommé" do
    sans = Project.create!(hub: @hub, name: "Sans to-dos", kind: "circle", creator: @orga, access: "all_access")
    action = creer!
    assert_raises(MeetingAction::NoTodolist) do
      action.promote!(by: @lecteur, project_id: sans.id)
    end
  end

  test "l'assigné est re-filtré au modèle : un id d'un autre hub ne s'assigne pas" do
    _projet, liste = projet_cible
    etranger = User.create!(email_address: "ailleurs2@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")
    action = creer!

    recording = action.promote!(by: @lecteur, todolist_recording_id: liste.id, assignee_id: etranger.id)
    assert_empty recording.recordable.assignee_ids
  end

  # Retour Michael (2026-10-13) — une action se confie à PLUSIEURS personnes.
  test "assign! pose plusieurs assignés sur la tâche née, le premier devient porteur, l'étranger est ignoré" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    etranger = User.create!(email_address: "ailleurs3@example.com", password: "password", full_name: "Ailleurs")
    Membership.create!(user: etranger, hub: hubs(:catalunya), role: "member")
    action = creer!
    assert action.promoted?

    action.assign!([ @lecteur.id, etranger.id, @orga.id ])
    assert_equal [ @lecteur.id, @orga.id ].sort, action.todo_recording.recordable.assignee_ids.sort
    assert_equal @lecteur, action.reload.owner
    assert_equal [ @lecteur.id, @orga.id ].sort, action.assignee_ids.sort

    action.assign!([])
    assert_empty action.todo_recording.recordable.reload.assignee_ids
    assert_nil action.reload.owner_id
  end

  test "assign! sans tâche née ne garde que le porteur ; il diffuse même si seul le to-do bouge" do
    action = creer!
    assert_not action.promoted?
    action.assign!([ @orga.id, @lecteur.id ])
    assert_equal [ @orga ], action.reload.assignees

    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    promue = creer!(owner: @orga)
    assert_broadcasts flux_actions, 1 do
      promue.assign!([ @orga.id, @lecteur.id ])
    end
  end

  test "l'avertissement d'accès regarde TOUS les assignés, et nomme celui qui ne verra pas la tâche" do
    _projet, liste = projet_cible(access: "invite_only", membres: [ @lecteur ])
    sans_acces = User.create!(email_address: "sansacces@example.com", password: "password", full_name: "Zoé Sansaccès")
    Membership.create!(user: sans_acces, hub: @hub, role: "member")
    action = creer!
    action.promote!(by: @lecteur, todolist_recording_id: liste.id, assignee_id: @lecteur.id)
    assert action.assignee_has_project_access?

    action.assign!([ @lecteur.id, sans_acces.id ])
    assert_not action.assignee_has_project_access?
    assert_equal sans_acces, action.todo_assignee
  end

  test "promotion_targets ne propose que les couples projet·liste accessibles au promoteur" do
    _ouvert, liste_ouverte = projet_cible
    _ferme, liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga ])

    cibles = MeetingAction.promotion_targets(@lecteur, @hub)
    ids = cibles.map(&:last)
    assert_includes ids, liste_ouverte.id
    assert_not_includes ids, liste_fermee.id, "un projet invite_only hors adhésion ne s'offre pas"
    assert_includes cibles.map(&:first), "Pépinière-école · Aménagements"
  end

  # ── ISC-1453→1455 (CA du 2026-09-21) — groupement, projets, liste neuve ────

  test "promotion_groups groupe les listes PAR PROJET, projets par nom, listes dans l'ordre du todoset" do
    pepiniere, amenagements = projet_cible
    academy, cursus = projet_cible(name: "Academy")
    todoset = academy.tools.find_by(kind: "todoset").root_recording
    admin = Recording.compose!(bucket: academy, creator: @orga, parent: todoset, recordable: Todolist.new,
                               title: "Administratif", position: 5)
    _ferme, _liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga ])

    groupes = MeetingAction.promotion_groups(@lecteur, @hub)
    assert_equal [ academy, pepiniere ], groupes.map(&:first), "projets par nom, le fermé absent"
    assert_equal [ cursus.id, admin.id ], groupes.first.last.map(&:id), "listes dans l'ordre du todoset"
    assert_equal [ amenagements.id ], groupes.last.last.map(&:id)
    # La forme à plat en dérive, dans le même ordre.
    assert_equal [ "Academy · Aménagements", "Academy · Administratif", "Pépinière-école · Aménagements" ],
                 MeetingAction.promotion_targets(@lecteur, @hub).map(&:first)
  end

  test "promotion_projects ne propose que les projets où l'on ÉCRIT et qui ont l'outil To-dos" do
    pepiniere, _liste = projet_cible
    _ferme, _liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga ])
    vide = Project.create!(hub: @hub, name: "Tout neuf", kind: "circle", creator: @orga, access: "all_access")
    vide.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    sans_todos = Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @orga, access: "all_access")

    projets = MeetingAction.promotion_projects(@lecteur, @hub)
    assert_includes projets, pepiniere
    assert_includes projets, vide, "un projet outillé mais sans aucune liste est exactement le cas du geste"
    assert_not_includes projets, sans_todos
    assert_not_includes projets, Project.find_by!(name: "Comité restreint")
    assert_not_includes projets, @project, "Coordination n'a que le calendrier"
  end

  test "promote_into_new_list! crée la liste par la spine PUIS y déplace la tâche, dans une seule transaction" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    cible, _liste = projet_cible
    action = creer!
    assert action.promoted?, "décor : née avec sa tâche"
    todo_recording = action.todo_recording

    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 0 do
      action.promote_into_new_list!(by: @lecteur, project_id: cible.id, name: " Rentrée  2026 ")
    end
    liste = todo_recording.reload.parent
    assert_equal "Rentrée 2026", liste.title
    assert_equal cible.id, liste.bucket_id
    assert_equal cible.tools.find_by(kind: "todoset").root_recording, liste.parent, "une liste ORDINAIRE du todoset"
    assert_equal @lecteur, liste.creator
    assert_equal cible.id, todo_recording.bucket_id
    assert_includes MeetingAction.promotion_targets(@lecteur, @hub).map(&:last), liste.id
  end

  test "promote_into_new_list! compose la tâche quand elle n'est pas née (projet de réunion sans To-dos)" do
    cible, _liste = projet_cible
    action = creer!
    assert_not action.promoted?

    assert_difference -> { Todolist.count } => 1, -> { Todo.count } => 1 do
      action.promote_into_new_list!(by: @lecteur, project_id: cible.id, name: "Après le CA", assignee_id: @orga.id)
    end
    assert_equal "Après le CA", action.reload.todo_recording.parent.title
    assert_equal [ @orga.id ], action.todo_recording.recordable.assignee_ids
  end

  test "promote_into_new_list! refuse AU MODÈLE un projet fermé, un projet sans To-dos, un nom vide — et rien ne naît" do
    @project.install_tool!(kind: "todoset", name: "To-dos", creator: @orga)
    ferme, _liste_fermee = projet_cible(name: "Comité restreint", access: "invite_only", membres: [ @orga ])
    sans_todos = Project.create!(hub: @hub, name: "Sans outil", kind: "circle", creator: @orga, access: "all_access")
    cible, _liste = projet_cible
    action = creer!
    origine = action.todo_recording.parent_id

    assert_no_difference -> { Todolist.count } do
      assert_raises(MeetingAction::ProjectOffLimits) do
        action.promote_into_new_list!(by: @lecteur, project_id: ferme.id, name: "Forgée")
      end
      assert_raises(MeetingAction::ProjectOffLimits) do
        action.promote_into_new_list!(by: @lecteur, project_id: nil, name: "Forgée")
      end
      assert_raises(MeetingAction::NoTodolist) do
        action.promote_into_new_list!(by: @lecteur, project_id: sans_todos.id, name: "Forgée")
      end
      assert_raises(ArgumentError) do
        action.promote_into_new_list!(by: @lecteur, project_id: cible.id, name: "   ")
      end
    end
    assert_equal origine, action.todo_recording.reload.parent_id, "la tâche n'a pas bougé"
  end

  # ── La REPRISE (T6, ISC-817) ───────────────────────────────────────────────

  # Deux éditions du même type, dans le même hub — le décor minimum de la
  # continuité : juin porte les actions, septembre les reprend.
  def deux_editions!
    type = @hub.meeting_types.create!(name: "Semisto Day")
    @entry.update!(meeting_type: type)
    suivante = Recording.compose!(bucket: @project, creator: @orga, parent: @schedule,
      recordable: ScheduleEntry.new(starts_at: @entry.starts_at + 90.days, meeting_type: type),
      title: "Semisto Day — hiver").recordable
    suivante.designate_organizers!([ @orga.id ])
    suivante
  end

  test "carry_forward! recrée l'action dans l'édition suivante, porteur et provenance intacts" do
    suivante = deux_editions!
    source = creer!(owner: @orga)

    reprise = source.carry_forward!(to: suivante, by: @lecteur)

    assert_equal suivante.id, reprise.schedule_entry_id
    assert_equal source.body, reprise.body
    assert_equal @orga.id, reprise.owner_id, "le porteur voyage"
    assert_equal source.id, reprise.carried_from_id, "la provenance est gardée"
    assert_equal @lecteur, reprise.created_by, "c'est celui qui reprend qui crée la ligne"
    assert_equal [ reprise.id ], source.reload.carried_to.map(&:id)
  end

  test "carry_forward! est IDEMPOTENT — reprendre deux fois ne double pas la ligne" do
    suivante = deux_editions!
    source = creer!

    premiere = source.carry_forward!(to: suivante, by: @lecteur)
    seconde = source.carry_forward!(to: suivante, by: @orga)

    assert_equal premiere.id, seconde.id
    assert_equal 1, MeetingAction.where(schedule_entry_id: suivante.id).count
  end

  test "on ne reprend PAS une action soldée" do
    suivante = deux_editions!
    source = creer!
    source.settle!

    assert_raises(MeetingAction::AlreadySettled) { source.carry_forward!(to: suivante, by: @lecteur) }
  end

  test "on ne reprend QUE depuis l'édition précédente telle que CE lecteur la voit" do
    suivante = deux_editions!
    # Une réunion d'un projet FERMÉ au lecteur, plus récente que juin : pour
    # l'orga elle EST l'édition précédente, pour le lecteur elle n'existe pas.
    ferme = Project.create!(hub: @hub, name: "Comité restreint", kind: "circle", creator: @orga,
                            access: "invite_only")
    ferme.project_memberships.create!(user: @orga)
    calendrier = ferme.install_tool!(kind: "schedule", name: "Agenda", creator: @orga).root_recording
    secrete = Recording.compose!(bucket: ferme, creator: @orga, parent: calendrier,
      recordable: ScheduleEntry.new(starts_at: @entry.starts_at + 1.day, meeting_type: @entry.meeting_type),
      title: "Semisto Day — huis clos").recordable
    cachee = secrete.meeting_actions.create!(body: "Ce que le lecteur ne voit pas", created_by: @orga)

    assert_raises(MeetingAction::NotPreviousEdition) { cachee.carry_forward!(to: suivante, by: @lecteur) }
    assert_nothing_raised { cachee.carry_forward!(to: suivante, by: @orga) }
  end

  test "un porteur qui a quitté le hub laisse une reprise SANS porteur, pas une erreur" do
    suivante = deux_editions!
    partant = User.create!(email_address: "partant@example.com", password: "password", full_name: "Partant")
    Membership.create!(user: partant, hub: @hub, role: "member")
    source = creer!(owner: partant)
    partant.memberships.find_by(hub: @hub).destroy!

    reprise = source.carry_forward!(to: suivante, by: @lecteur)
    assert_nil reprise.owner_id
  end

  test "carried_source_ids nomme ce qui est DÉJÀ repris dans une édition" do
    suivante = deux_editions!
    reprise_source = creer!
    autre = creer!(body: "Pas encore reprise")
    reprise_source.carry_forward!(to: suivante, by: @lecteur)

    ids = MeetingAction.carried_source_ids(suivante)
    assert_includes ids, reprise_source.id
    assert_not_includes ids, autre.id
  end

  # ── Fusion de comptes ──────────────────────────────────────────────────────

  test "la fusion réécrit owner_id ET created_by_id vers le survivant" do
    doublon = User.create!(email_address: "doublon@example.com", password: "password", full_name: "Doublon")
    Membership.create!(user: doublon, hub: @hub, role: "member")
    action = creer!(created_by: doublon, owner: doublon)

    @lecteur.merge_into!(doublon, actor: @orga)

    action.reload
    assert_equal @lecteur.id, action.owner_id
    assert_equal @lecteur.id, action.created_by_id
  end

  private

  def schedule_entry_path_for_test
    Rails.application.routes.url_helpers.schedule_entry_path(@recording)
  end
end
